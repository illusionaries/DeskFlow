#include "Common.h"

using namespace metal;

struct WindowVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex WindowVertexOut windowVertex(uint vertexID [[vertex_id]], constant WindowUniforms &uniforms [[buffer(0)]]) {
    const float2 vertices[6] = {
        float2(-0.5, -0.5), float2(0.5, -0.5), float2(-0.5, 0.5),
        float2(-0.5, 0.5), float2(0.5, -0.5), float2(0.5, 0.5)
    };
    float2 local = vertices[vertexID] * uniforms.size;
    WindowVertexOut out;
    out.position = uniforms.viewProjection * uniforms.model * float4(local, 0.0, 1.0);
    out.uv = float2(vertices[vertexID].x + 0.5, 0.5 - vertices[vertexID].y);
    return out;
}

fragment float4 windowFragment(WindowVertexOut in [[stage_in]],
                               constant WindowUniforms &uniforms [[buffer(0)]],
                               texture2d<float> content [[texture(0)]]) {
    constexpr sampler contentSampler(filter::linear, address::clamp_to_edge);
    float aspect = uniforms.size.x / max(uniforms.size.y, 0.001);
    float2 p = (in.uv - 0.5) * float2(aspect, 1.0);
    float2 bounds = float2(aspect, 1.0) * 0.5;
    float radius = min(uniforms.cornerRadius, 0.12);
    float distance = length(max(abs(p) - bounds + radius, 0.0)) - radius;
    float antialiasing = max(fwidth(distance), 0.0005);
    float alpha = 1.0 - smoothstep(-antialiasing, antialiasing, distance);
    if (alpha < 0.005) {
        discard_fragment();
    }

    float4 sampled = content.sample(contentSampler, in.uv);
    float luminance = dot(sampled.rgb, float3(0.2126, 0.7152, 0.0722));
    float3 color = mix(float3(luminance) * 0.72, sampled.rgb, uniforms.focused);
    color *= mix(0.72, 1.0, uniforms.focused);

    float border = smoothstep(-0.025, -0.004, distance) * alpha;
    color += border * float3(0.18, 0.25, 0.34);
    color += uniforms.hovered * smoothstep(-0.018, -0.002, distance) * float3(0.12, 0.55, 0.9);

    if (uniforms.reticleVisible > 0.5) {
        float reticleDistance = length((in.uv - uniforms.reticleUV) * float2(aspect, 1.0));
        float glow = exp(-reticleDistance * 150.0) * 0.8;
        float ring = 1.0 - smoothstep(0.002, 0.006, abs(reticleDistance - 0.012));
        color += (glow + ring * 0.8) * float3(0.2, 0.85, 1.0);
    }

    if (uniforms.reflection > 0.5) {
        color *= 0.65;
        alpha *= 0.55;
    }
    return float4(color, sampled.a * alpha * uniforms.opacity);
}

struct LabelVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex LabelVertexOut labelVertex(uint vertexID [[vertex_id]], constant LabelUniforms &uniforms [[buffer(0)]]) {
    const float2 vertices[6] = {
        float2(-0.5, -0.5), float2(0.5, -0.5), float2(-0.5, 0.5),
        float2(-0.5, 0.5), float2(0.5, -0.5), float2(0.5, 0.5)
    };
    LabelVertexOut out;
    out.position = uniforms.viewProjection * uniforms.model * float4(vertices[vertexID] * uniforms.size, 0.0, 1.0);
    out.uv = float2(vertices[vertexID].x + 0.5, 0.5 - vertices[vertexID].y);
    return out;
}

fragment float4 labelFragment(LabelVertexOut in [[stage_in]],
                              constant LabelUniforms &uniforms [[buffer(0)]],
                              texture2d<float> content [[texture(0)]]) {
    constexpr sampler contentSampler(filter::linear, address::clamp_to_edge);
    float4 sampled = content.sample(contentSampler, in.uv);
    float alpha = sampled.a * uniforms.opacity;
    float3 color = sampled.rgb * uniforms.opacity;
    if (uniforms.reflection > 0.5) {
        color *= 0.65;
        alpha *= 0.55;
    }
    if (alpha < 0.005) {
        discard_fragment();
    }
    return float4(color, alpha);
}
