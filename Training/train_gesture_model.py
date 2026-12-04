#!/usr/bin/env python3
import argparse
import json
import random
from pathlib import Path

import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim

FEATURE_COUNT = 14
CLASS_COUNT = 4


def sample_features(rng, label):
    center_y = rng.uniform(0.08, 0.95)
    if label == 0:
        pose = rng.choice(("partial", "down"))
        if pose == "partial":
            extensions = [rng.uniform(0.8, 1.8) for _ in range(4)]
            alignments = [rng.uniform(-0.5, 0.8) for _ in range(4)]
            thumb = rng.uniform(0.8, 1.6)
            fingers_up = rng.uniform(-0.4, 1.3)
            spread = rng.uniform(0.15, 0.85)
        else:
            extensions = [rng.uniform(1.55, 2.2) for _ in range(4)]
            alignments = [rng.uniform(0.65, 1.0) for _ in range(4)]
            thumb = rng.uniform(1.1, 1.9)
            fingers_up = rng.uniform(-2.1, -0.65)
            spread = rng.uniform(0.45, 1.2)
    elif label == 3:
        extensions = [rng.uniform(0.65, 1.28) for _ in range(4)]
        alignments = [rng.uniform(-0.85, 0.3) for _ in range(4)]
        thumb = rng.uniform(0.65, 1.3)
        fingers_up = rng.uniform(-0.35, 0.85)
        spread = rng.uniform(0.08, 0.5)
    else:
        extensions = [rng.uniform(1.5, 2.25) for _ in range(4)]
        alignments = [rng.uniform(0.58, 1.0) for _ in range(4)]
        thumb = rng.uniform(1.05, 1.95)
        fingers_up = rng.uniform(0.85, 2.5)
        spread = rng.uniform(0.4, 1.25)
        center_y = rng.uniform(0.08, 0.48) if label == 1 else rng.uniform(0.55, 0.96)

    center_x = rng.uniform(0.08, 0.92)
    hand_scale = rng.uniform(0.07, 0.38)
    features = [(value - 1.35) / 0.65 for value in extensions]
    features += alignments
    features += [(thumb - 1.2) / 0.7, fingers_up / 2.5, spread / 1.2]
    features += [center_y * 2 - 1, center_x * 2 - 1, hand_scale * 4]
    return features


def make_dataset(count, seed):
    rng = random.Random(seed)
    rows = []
    labels = []
    for index in range(count):
        label = index % CLASS_COUNT
        rows.append(sample_features(rng, label))
        labels.append(label)
    combined = list(zip(rows, labels))
    rng.shuffle(combined)
    rows, labels = zip(*combined)
    return mx.array(rows), mx.array(labels)


class GestureMLP(nn.Module):
    def __init__(self):
        super().__init__()
        self.first = nn.Linear(FEATURE_COUNT, 24)
        self.second = nn.Linear(24, 12)
        self.output = nn.Linear(12, CLASS_COUNT)

    def __call__(self, x):
        x = nn.relu(self.first(x))
        x = nn.relu(self.second(x))
        return self.output(x)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--steps", type=int, default=500)
    args = parser.parse_args()

    mx.set_default_device(mx.gpu)
    model = GestureMLP()
    mx.eval(model.parameters())
    optimizer = optim.Adam(learning_rate=0.008)
    train_x, train_y = make_dataset(9000, 42)
    test_x, test_y = make_dataset(1800, 43)

    def loss_fn(params):
        model.update(params)
        return nn.losses.cross_entropy(model(train_x), train_y, reduction="mean")

    for step in range(args.steps):
        loss, gradients = mx.value_and_grad(loss_fn)(model.trainable_parameters())
        optimizer.update(model, gradients)
        mx.eval(model.parameters(), optimizer.state, loss)
        if step % 100 == 0:
            print(f"step={step} loss={loss.item():.5f}")

    predictions = mx.argmax(model(test_x), axis=1)
    accuracy = mx.mean(predictions == test_y).item()
    print(f"validation_accuracy={accuracy:.4f}")
    if accuracy < 0.97:
        raise RuntimeError("Validation accuracy is too low; refusing to export the model")

    def layer(module):
        return {
            "weight": module.weight.tolist(),
            "bias": module.bias.tolist(),
        }

    payload = {
        "formatVersion": 2,
        "featureCount": FEATURE_COUNT,
        "classes": ["other", "open_palm", "raised_palm", "fist"],
        "training": "Procedurally varied hand-landmark geometry; MLX GPU training",
        "first": layer(model.first),
        "second": layer(model.second),
        "output": layer(model.output),
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(payload, indent=2) + "\n")


if __name__ == "__main__":
    main()
