#include <metal_stdlib>
using namespace metal;

constant float fullTurn = 2.0f * M_PI_F;

static float echo(float2 position, float2 offset, float radius, float turn,
                  float dotRadius, float restingOpacity) {
    float bearing = atan2(offset.y, offset.x) / fullTurn;
    float age = fract(turn - bearing);
    float brightness = exp2(-10.0f * age);
    float distance = length(position - offset * radius);
    float dot = 1.0f - smoothstep(dotRadius - 0.5f, dotRadius + 0.5f, distance);
    float haloRadius = dotRadius + 2.0f + 7.0f * (1.0f - brightness);
    float halo = 1.0f - smoothstep(0.25f, 1.1f, abs(distance - haloRadius));
    return max(dot * mix(restingOpacity, 1.0f, brightness), halo * brightness * 0.75f);
}

// The input rectangle is the diameter of the scope, in SwiftUI points.
[[ stitchable ]] half4 radarSweep(float2 position, half4 tint, float radius, float turn, float restingOpacity) {
    float2 relative = position - float2(radius);
    float distance = length(relative);
    float edge = 1.0f - smoothstep(radius - 1.0f, radius, distance);
    if (edge <= 0.0f) return half4(0);

    // Screen y increases downwards, so increasing the bearing sweeps clockwise.
    float bearing = atan2(relative.y, relative.x) / fullTurn;
    float age = fract(turn - bearing);
    float trail = 0.39f * pow(max(0.0f, 1.0f - age / 0.20f), 2.0f);
    float2 heading = float2(cos(turn * fullTurn), sin(turn * fullTurn));
    float alongBeam = max(0.0f, dot(relative, heading));
    float beamDistance = length(relative - alongBeam * heading);
    float beam = 0.88f * (1.0f - smoothstep(0.35f, 1.35f, beamDistance));
    float signal = max(trail, beam);

    // Fixed decorative returns light up as the leading edge crosses their bearings.
    signal = max(signal, echo(relative, float2(-0.40f, -0.25f), radius, turn, 2.8f, restingOpacity));
    signal = max(signal, echo(relative, float2( 0.17f,  0.47f), radius, turn, 2.6f, restingOpacity));
    signal = max(signal, echo(relative, float2( 0.39f, -0.48f), radius, turn, 2.4f, restingOpacity));
    signal = max(signal, echo(relative, float2(-0.61f,  0.32f), radius, turn, 2.3f, restingOpacity));
    float hub = 0.9f * (1.0f - smoothstep(1.8f, 2.7f, distance));
    return tint * half(max(hub, signal) * edge);
}
