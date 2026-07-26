import Foundation

/// Paper Halftone Dots fragment/vertex — compiled at runtime via `MTLDevice.makeLibrary(source:)`.
enum HalftoneDotsMetalSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct HalftoneDotsUniforms {
        float2 resolution;
        float imageAspectRatio;
        float type;
        float grid;
        float size;
        float radius;
        float contrast;
        float grainMixer;
        float grainOverlay;
        float grainSize;
        float originalColors;
        float inverted;
        float _pad0;
        float _pad1;
        float _pad2;
        float4 colorFront;
        float4 colorBack;
    };

    struct LumBallResult {
        float ball;
        float4 ballColor;
    };

    float hash21(float2 p) {
        p = fract(p * float2(0.3183099, 0.3678794)) + 0.1;
        p += dot(p, p + 19.19);
        return fract(p.x * p.y);
    }

    float2 rotate(float2 uv, float th) {
        float c = cos(th);
        float s = sin(th);
        return float2(c * uv.x + s * uv.y, -s * uv.x + c * uv.y);
    }

    float valueNoise(float2 st) {
        float2 i = floor(st);
        float2 f = fract(st);
        float a = hash21(i);
        float b = hash21(i + float2(1.0, 0.0));
        float c = hash21(i + float2(0.0, 1.0));
        float d = hash21(i + float2(1.0, 1.0));
        float2 u = f * f * (3.0 - 2.0 * f);
        float x1 = mix(a, b, u.x);
        float x2 = mix(c, d, u.x);
        return mix(x1, x2, u.y);
    }

    float lst(float edge0, float edge1, float x) {
        return clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
    }

    float sst(float edge0, float edge1, float x) {
        return smoothstep(edge0, edge1, x);
    }

    float getCircle(float2 uv, float r, float baseR) {
        r = mix(0.25 * baseR, 0.0, r);
        float d = length(uv - 0.5);
        float aa = fwidth(d);
        return 1.0 - smoothstep(r - aa, r + aa, d);
    }

    float getCell(float2 uv) {
        float insideX = step(0.0, uv.x) * (1.0 - step(1.0, uv.x));
        float insideY = step(0.0, uv.y) * (1.0 - step(1.0, uv.y));
        return insideX * insideY;
    }

    float getCircleWithHole(float2 uv, float r, float baseR) {
        float cell = getCell(uv);
        r = mix(0.75 * baseR, 0.0, r);
        float rMod = fmod(r, 0.5);
        float d = length(uv - 0.5);
        float aa = fwidth(d);
        float circle = 1.0 - smoothstep(rMod - aa, rMod + aa, d);
        if (r < 0.5) {
            return circle;
        }
        return cell - circle;
    }

    float getGooeyBall(float2 uv, float r, float baseR, float grid) {
        float d = length(uv - 0.5);
        float sizeRadius = 0.3;
        if (grid > 0.5) {
            sizeRadius = 0.42;
        }
        sizeRadius = mix(sizeRadius * baseR, 0.0, r);
        d = 1.0 - sst(0.0, sizeRadius, d);
        d = pow(d, 2.0 + baseR);
        return d;
    }

    float getSoftBall(float2 uv, float r, float baseR) {
        float d = length(uv - 0.5);
        float sizeRadius = clamp(baseR, 0.0, 1.0);
        sizeRadius = mix(0.5 * sizeRadius, 0.0, r);
        d = 1.0 - lst(0.0, sizeRadius, d);
        float powRadius = 1.0 - lst(0.0, 2.0, baseR);
        d = pow(d, 4.0 + 3.0 * powRadius);
        return d;
    }

    float getUvFrame(float2 uv, float2 pad) {
        float aa = 0.0001;
        float left   = smoothstep(-pad.x, -pad.x + aa, uv.x);
        float right  = smoothstep(1.0 + pad.x, 1.0 + pad.x - aa, uv.x);
        float bottom = smoothstep(-pad.y, -pad.y + aa, uv.y);
        float top    = smoothstep(1.0 + pad.y, 1.0 + pad.y - aa, uv.y);
        return left * right * bottom * top;
    }

    float sigmoid(float x, float k) {
        return 1.0 / (1.0 + exp(-k * (x - 0.5)));
    }

    float getLumAtPx(
        float2 uv,
        float contrast,
        float inverted,
        texture2d<float> sourceTexture,
        sampler sourceSampler
    ) {
        float4 tex = sourceTexture.sample(sourceSampler, uv);
        float3 color = float3(
            sigmoid(tex.r, contrast),
            sigmoid(tex.g, contrast),
            sigmoid(tex.b, contrast)
        );
        float lum = dot(float3(0.2126, 0.7152, 0.0722), color);
        lum = mix(1.0, lum, tex.a);
        if (inverted > 0.5) {
            lum = 1.0 - lum;
        }
        return lum;
    }

    LumBallResult getLumBall(
        float2 p,
        float2 pad,
        float2 inCellOffset,
        float contrast,
        float baseR,
        float stepSize,
        float type,
        float grid,
        float inverted,
        texture2d<float> sourceTexture,
        sampler sourceSampler
    ) {
        LumBallResult result;
        result.ball = 0.0;
        result.ballColor = float4(0.0);

        p += inCellOffset;
        float2 uv_i = floor(p);
        float2 uv_f = fract(p);
        float2 samplingUV = (uv_i + 0.5 - inCellOffset) * pad + float2(0.5);
        float outOfFrame = getUvFrame(samplingUV, pad * stepSize);

        float lum = getLumAtPx(samplingUV, contrast, inverted, sourceTexture, sourceSampler);
        float4 ballColor = sourceTexture.sample(sourceSampler, samplingUV);
        ballColor.rgb *= ballColor.a;
        ballColor *= outOfFrame;

        float ball = 0.0;
        int dotType = int(floor(type));
        if (dotType == 0) {
            ball = getCircle(uv_f, lum, baseR);
        } else if (dotType == 1) {
            ball = getGooeyBall(uv_f, lum, baseR, grid);
        } else if (dotType == 2) {
            ball = getCircleWithHole(uv_f, lum, baseR);
        } else {
            ball = getSoftBall(uv_f, lum, baseR);
        }

        result.ball = ball * outOfFrame;
        result.ballColor = ballColor;
        return result;
    }

    struct RasterizerData {
        float4 position [[position]];
        float2 uv;
    };

    vertex RasterizerData halftoneDotsVertex(uint vertexID [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        float2 pos = positions[vertexID];
        RasterizerData out;
        out.position = float4(pos, 0.0, 1.0);
        out.uv = float2((pos.x + 1.0) * 0.5, 1.0 - (pos.y + 1.0) * 0.5);
        return out;
    }

    fragment float4 halftoneDotsFragment(
        RasterizerData in [[stage_in]],
        constant HalftoneDotsUniforms &u [[buffer(0)]],
        texture2d<float> sourceTexture [[texture(0)]],
        sampler sourceSampler [[sampler(0)]]
    ) {
        float stepMultiplier = 1.0;
        int dotType = int(floor(u.type));
        if (dotType == 0) {
            stepMultiplier = 2.0;
        } else if (dotType == 1 || dotType == 3) {
            stepMultiplier = 6.0;
        }

        float cellsPerSide = mix(300.0, 7.0, pow(u.size, 0.7));
        cellsPerSide /= stepMultiplier;
        float cellSizeY = 1.0 / cellsPerSide;
        float2 pad = cellSizeY * float2(1.0 / u.imageAspectRatio, 1.0);
        if (dotType == 1 && u.grid > 0.5) {
            pad *= 0.7;
        }

        float2 uv = in.uv;
        uv -= float2(0.5);
        uv /= pad;

        float contrast = mix(0.0, 15.0, pow(u.contrast, 1.5));
        float baseRadius = u.radius;
        if (u.originalColors > 0.5) {
            contrast = mix(0.1, 4.0, pow(u.contrast, 2.0));
            baseRadius = 2.0 * pow(0.5 * u.radius, 0.3);
        }

        float totalShape = 0.0;
        float3 totalColor = float3(0.0);
        float totalOpacity = 0.0;

        float stepSize = 1.0 / stepMultiplier;
        const int MAX_STEPS = 6;

        for (int ix = 0; ix < MAX_STEPS; ix++) {
            float x = -0.5 + float(ix) * stepSize;
            if (x >= 0.5 - 1e-5) break;
            for (int iy = 0; iy < MAX_STEPS; iy++) {
                float y = -0.5 + float(iy) * stepSize;
                if (y >= 0.5 - 1e-5) break;

                float2 offset = float2(x, y);

                if (u.grid > 0.5) {
                    float rowIndex = floor((y + 0.5) / stepSize);
                    float colIndex = floor((x + 0.5) / stepSize);
                    if (stepSize == 1.0) {
                        rowIndex = floor(uv.y + y + 1.0);
                        if (dotType == 1) {
                            colIndex = floor(uv.x + x + 1.0);
                        }
                    }
                    if (dotType == 1) {
                        if (fmod(rowIndex + colIndex, 2.0) == 1.0) {
                            continue;
                        }
                    } else {
                        if (fmod(rowIndex, 2.0) == 1.0) {
                            offset.x += 0.5 * stepSize;
                        }
                    }
                }

                LumBallResult lumBall = getLumBall(
                    uv,
                    pad,
                    offset,
                    contrast,
                    baseRadius,
                    stepSize,
                    u.type,
                    u.grid,
                    u.inverted,
                    sourceTexture,
                    sourceSampler
                );
                float shape = lumBall.ball;
                float4 ballColor = lumBall.ballColor;
                totalColor += ballColor.rgb * shape;
                totalShape += shape;
                totalOpacity += shape;
            }
        }

        const float eps = 1e-4;
        totalColor /= max(totalShape, eps);
        totalOpacity /= max(totalShape, eps);

        float finalShape = 0.0;
        if (dotType == 0) {
            finalShape = min(1.0, totalShape);
        } else if (dotType == 1) {
            float aa = fwidth(totalShape);
            float th = 0.5;
            finalShape = smoothstep(th - aa, th + aa, totalShape);
        } else if (dotType == 2) {
            finalShape = min(1.0, totalShape);
        } else {
            finalShape = totalShape;
        }

        float2 grainSize = mix(2000.0, 200.0, u.grainSize) * float2(1.0, 1.0 / u.imageAspectRatio);
        float2 grainUV = in.uv - 0.5;
        grainUV *= grainSize;
        grainUV += 0.5;
        float grain = valueNoise(grainUV);
        grain = smoothstep(0.55, 0.7 + 0.2 * u.grainMixer, grain);
        grain *= u.grainMixer;
        finalShape = mix(finalShape, 0.0, grain);

        float3 color = float3(0.0);
        float opacity = 0.0;

        if (u.originalColors > 0.5) {
            color = totalColor * finalShape;
            opacity = totalOpacity * finalShape;

            float3 bgColor = u.colorBack.rgb * u.colorBack.a;
            color = color + bgColor * (1.0 - opacity);
            opacity = opacity + u.colorBack.a * (1.0 - opacity);
        } else {
            float3 fgColor = u.colorFront.rgb * u.colorFront.a;
            float fgOpacity = u.colorFront.a;
            float3 bgColor = u.colorBack.rgb * u.colorBack.a;
            float bgOpacity = u.colorBack.a;

            color = fgColor * finalShape;
            opacity = fgOpacity * finalShape;
            color += bgColor * (1.0 - opacity);
            opacity += bgOpacity * (1.0 - opacity);
        }

        float grainOverlay = valueNoise(rotate(grainUV, 1.0) + float2(3.0));
        grainOverlay = mix(grainOverlay, valueNoise(rotate(grainUV, 2.0) + float2(-1.0)), 0.5);
        grainOverlay = pow(grainOverlay, 1.3);

        float grainOverlayV = grainOverlay * 2.0 - 1.0;
        float3 grainOverlayColor = float3(step(0.0, grainOverlayV));
        float grainOverlayStrength = u.grainOverlay * abs(grainOverlayV);
        grainOverlayStrength = pow(grainOverlayStrength, 0.8);
        color = mix(color, grainOverlayColor, 0.5 * grainOverlayStrength);

        opacity += 0.5 * grainOverlayStrength;
        opacity = clamp(opacity, 0.0, 1.0);

        return float4(color, opacity);
    }
    """
}
