#include "Common.h"

using namespace metal;

struct PostVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex PostVertexOut postVertex(uint vertexID [[vertex_id]]) {
    const float2 positions[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    PostVertexOut out;
    out.position = float4(positions[vertexID], 0, 1);
    out.uv = positions[vertexID] * 0.5 + 0.5;
    out.uv.y = 1.0 - out.uv.y;
    return out;
}

fragment float4 brightPassFragment(PostVertexOut in [[stage_in]],
                                   constant PostUniforms &uniforms [[buffer(0)]],
                                   texture2d<float> source [[texture(0)]]) {
    constexpr sampler sourceSampler(filter::linear, address::clamp_to_edge);
    float3 color = source.sample(sourceSampler, in.uv).rgb;
    float brightness = max(max(color.r, color.g), color.b);
    float contribution = max(brightness - uniforms.parameters.y, 0.0) / max(brightness, 0.0001);
    return float4(color * contribution, 1.0);
}

fragment float4 kawaseBlurFragment(PostVertexOut in [[stage_in]],
                                   constant PostUniforms &uniforms [[buffer(0)]],
                                   texture2d<float> source [[texture(0)]]) {
    constexpr sampler sourceSampler(filter::linear, address::clamp_to_edge);
    float2 texel = 1.0 / float2(source.get_width(), source.get_height());
    float2 offset = texel * (uniforms.parameters.x + 0.5);
    float3 color = source.sample(sourceSampler, in.uv + float2(-offset.x, -offset.y)).rgb;
    color += source.sample(sourceSampler, in.uv + float2(offset.x, -offset.y)).rgb;
    color += source.sample(sourceSampler, in.uv + float2(-offset.x, offset.y)).rgb;
    color += source.sample(sourceSampler, in.uv + float2(offset.x, offset.y)).rgb;
    color += source.sample(sourceSampler, in.uv).rgb * 2.0;
    return float4(color / 6.0, 1.0);
}

static float3 acesToneMap(float3 color) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((color * (a * color + b)) / (color * (c * color + d) + e), 0.0, 1.0);
}

fragment float4 compositeFragment(PostVertexOut in [[stage_in]],
                                  constant PostUniforms &uniforms [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> bloom [[texture(1)]]) {
    constexpr sampler sourceSampler(filter::linear, address::clamp_to_edge);
    float3 sceneColor = scene.sample(sourceSampler, in.uv).rgb;
    float3 bloomColor = uniforms.parameters.z > 0.5 ? bloom.sample(sourceSampler, in.uv).rgb : float3(0.0);
    float3 color = sceneColor + bloomColor * uniforms.parameters.z * 0.32;
    color *= uniforms.parameters.w;
    color = acesToneMap(color);
    float2 centered = in.uv - 0.5;
    float vignette = 1.0 - dot(centered, centered) * 0.28;
    color = pow(max(color * vignette, 0.0), float3(1.0 / 2.2));
    return float4(color, 1.0);
}
