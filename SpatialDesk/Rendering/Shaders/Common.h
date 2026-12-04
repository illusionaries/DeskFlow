#pragma once

#include <simd/simd.h>

#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
#endif

typedef struct {
    matrix_float4x4 viewProjection;
    matrix_float4x4 model;
    vector_float2 size;
    float opacity;
    float hovered;
    float focused;
    float reflection;
    vector_float2 reticleUV;
    float reticleVisible;
    float cornerRadius;
} WindowUniforms;

typedef struct {
    matrix_float4x4 viewProjection;
    matrix_float4x4 model;
    vector_float2 size;
    float opacity;
    float reflection;
} LabelUniforms;

typedef struct {
    matrix_float4x4 viewProjection;
    vector_float4 cameraAndTime;
    vector_float4 parameters;
    vector_float2 viewportSize;
} FloorUniforms;

typedef struct {
    vector_float4 parameters;
} PostUniforms;
