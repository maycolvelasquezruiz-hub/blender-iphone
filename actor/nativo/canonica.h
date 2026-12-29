/* SPDX-License-Identifier: GPL-2.0-or-later
 * Los 52 gestos en el orden de ARKit, y la cara de molde de MediaPipe (Apache 2.0) para medir el giro. */
#pragma once

static const char *const AM_GESTOS[52] = {
    "browDownLeft", "browDownRight", "browInnerUp", "browOuterUpLeft",
    "browOuterUpRight", "cheekPuff", "cheekSquintLeft", "cheekSquintRight",
    "eyeBlinkLeft", "eyeBlinkRight", "eyeLookDownLeft", "eyeLookDownRight",
    "eyeLookInLeft", "eyeLookInRight", "eyeLookOutLeft", "eyeLookOutRight",
    "eyeLookUpLeft", "eyeLookUpRight", "eyeSquintLeft", "eyeSquintRight",
    "eyeWideLeft", "eyeWideRight", "jawForward", "jawLeft",
    "jawOpen", "jawRight", "mouthClose", "mouthDimpleLeft",
    "mouthDimpleRight", "mouthFrownLeft", "mouthFrownRight", "mouthFunnel",
    "mouthLeft", "mouthLowerDownLeft", "mouthLowerDownRight", "mouthPressLeft",
    "mouthPressRight", "mouthPucker", "mouthRight", "mouthRollLower",
    "mouthRollUpper", "mouthShrugLower", "mouthShrugUpper", "mouthSmileLeft",
    "mouthSmileRight", "mouthStretchLeft", "mouthStretchRight", "mouthUpperUpLeft",
    "mouthUpperUpRight", "noseSneerLeft", "noseSneerRight", "tongueOut",
};

struct AMPuntoMolde {
  int id;
  float peso, x, y, z;
};
static const int AM_N_CANONICA = 33;
static const AMPuntoMolde AM_CANONICA[AM_N_CANONICA] = {
    {4, 0.07091f, 0.0f, -0.463f, 7.587f},
    {6, 0.0321f, 0.0f, 2.473f, 5.789f},
    {10, 0.00845f, 0.0f, 8.262f, 4.482f},
    {33, 0.05872f, -4.446f, 2.664f, 3.173f},
    {54, 0.00767f, -6.279f, 6.615f, 1.426f},
    {67, 0.00908f, -3.524f, 8.006f, 3.729f},
    {117, 0.00979f, -5.259f, 0.946f, 2.974f},
    {119, 0.01457f, -3.301f, 0.862f, 3.873f},
    {121, 0.01859f, -1.821f, 1.468f, 4.224f},
    {127, 0.0052f, -7.743f, 2.365f, -2.005f},
    {129, 0.12063f, -1.786f, -0.978f, 4.85f},
    {132, 0.00556f, -7.271f, -2.891f, -2.252f},
    {133, 0.05329f, -1.856f, 2.585f, 3.758f},
    {136, 0.06689f, -5.085f, -7.179f, 0.715f},
    {143, 0.01482f, -6.408f, 2.236f, 1.561f},
    {147, 0.01426f, -6.235f, -1.944f, 1.664f},
    {198, 0.02546f, -1.247f, 0.23f, 5.681f},
    {205, 0.04725f, -3.833f, -1.537f, 4.138f},
    {263, 0.05872f, 4.446f, 2.664f, 3.173f},
    {284, 0.00767f, 6.279f, 6.615f, 1.426f},
    {297, 0.00908f, 3.524f, 8.006f, 3.729f},
    {346, 0.00979f, 5.259f, 0.946f, 2.974f},
    {348, 0.01457f, 3.301f, 0.862f, 3.873f},
    {350, 0.01859f, 1.821f, 1.468f, 4.224f},
    {356, 0.0052f, 7.743f, 2.365f, -2.005f},
    {358, 0.12063f, 1.786f, -0.978f, 4.85f},
    {361, 0.00556f, 7.271f, -2.891f, -2.252f},
    {362, 0.05329f, 1.856f, 2.585f, 3.758f},
    {365, 0.06689f, 5.085f, -7.179f, 0.715f},
    {372, 0.01482f, 6.408f, 2.236f, 1.561f},
    {376, 0.01426f, 6.235f, -1.944f, 1.664f},
    {420, 0.02546f, 1.247f, 0.23f, 5.681f},
    {425, 0.04725f, 3.833f, -1.537f, 4.138f},
};
