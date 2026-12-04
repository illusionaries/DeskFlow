#include "Common.h"

using namespace metal;

struct FloorVertexOut {
    float4 position [[position]];
    float3 worldPosition;
};

vertex FloorVertexOut floorVertex(uint vertexID [[vertex_id]], constant FloorUniforms &uniforms [[buffer(0)]]) {
    const float2 vertices[6] = {
        float2(-1, -1), float2(1, -1), float2(-1, 1),
        float2(-1, 1), float2(1, -1), float2(1, 1)
    };
    float2 point = vertices[vertexID] * 80.0;
    FloorVertexOut out;
    out.worldPosition = float3(point.x, -2.25 + uniforms.parameters.y, point.y);
    out.position = uniforms.viewProjection * float4(out.worldPosition, 1.0);
    return out;
}

fragment float4 floorFragment(FloorVertexOut in [[stage_in]],
                              constant FloorUniforms &uniforms [[buffer(0)]],
                              texture2d<float> reflectionTexture [[texture(0)]]) {
    constexpr sampler floorSampler(filter::linear, address::clamp_to_edge);
    float2 coordinate = abs(fract(in.worldPosition.xz - 0.5) - 0.5) / max(fwidth(in.worldPosition.xz), 0.0001);
    float fineGrid = 1.0 - min(min(coordinate.x, coordinate.y), 1.0);
    float2 majorCoordinate = abs(fract(in.worldPosition.xz / 5.0 - 0.5) - 0.5) / max(fwidth(in.worldPosition.xz / 5.0), 0.0001);
    float majorGrid = 1.0 - min(min(majorCoordinate.x, majorCoordinate.y), 1.0);
    float fog = exp(-length(in.worldPosition.xz - uniforms.cameraPosition.xz) * 0.022);

    float3 color = float3(0.012, 0.019, 0.032);
    color += (fineGrid * 0.025 + majorGrid * 0.065) * fog * float3(0.22, 0.5, 0.75);
    float2 screenUV = in.position.xy / uniforms.viewportSize;
    float2 blur = (1.5 + length(in.worldPosition.xz) * 0.025) / uniforms.viewportSize;
    float3 reflection = reflectionTexture.sample(floorSampler, screenUV).rgb * 0.4;
    reflection += reflectionTexture.sample(floorSampler, screenUV + float2(blur.x, 0)).rgb * 0.15;
    reflection += reflectionTexture.sample(floorSampler, screenUV - float2(blur.x, 0)).rgb * 0.15;
    reflection += reflectionTexture.sample(floorSampler, screenUV + float2(0, blur.y)).rgb * 0.15;
    reflection += reflectionTexture.sample(floorSampler, screenUV - float2(0, blur.y)).rgb * 0.15;
    color = mix(color, color + reflection * 0.55, uniforms.parameters.x * fog);
    float3 background = float3(0.004, 0.007, 0.016);
    return float4(mix(background, color, fog), 1.0);
}
