import Foundation

/// Paper Image Dithering fragment/vertex — compiled at runtime via `MTLDevice.makeLibrary(source:)`.
enum ImageDitheringMetalSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct ImageDitheringUniforms {
        float2 resolution;
        float pixelRatio;
        float imageAspectRatio;
        float type;
        float pxSize;
        float colorSteps;
        float originalColors;
        float inverted;
        float _pad0;
        float4 colorFront;
        float4 colorBack;
        float4 colorHighlight;
    };

    float hash21(float2 p) {
        p = fract(p * float2(0.3183099, 0.3678794)) + 0.1;
        p += dot(p, p + 19.19);
        return fract(p.x * p.y);
    }

    float getUvFrame(float2 uv, float2 pad) {
        float aa = 0.0001;
        float left   = smoothstep(-pad.x, -pad.x + aa, uv.x);
        float right  = smoothstep(1.0 + pad.x, 1.0 + pad.x - aa, uv.x);
        float bottom = smoothstep(-pad.y, -pad.y + aa, uv.y);
        float top    = smoothstep(1.0 + pad.y, 1.0 + pad.y - aa, uv.y);
        return left * right * bottom * top;
    }

    float2 getImageUVContain(float2 uv, float imageAspect, float2 resolution) {
        // Drawable is already aspect-fit to the image (SwiftUI). Sample 1:1.
        // UV origin top-left — matches MTKTextureLoader .originTopLeft.
        return uv;
    }

    constant int bayer2x2[4] = {0, 2, 3, 1};
    constant int bayer4x4[16] = {
        0, 8, 2, 10,
        12, 4, 14, 6,
        3, 11, 1, 9,
        15, 7, 13, 5
    };
    constant int bayer8x8[64] = {
        0, 32, 8, 40, 2, 34, 10, 42,
        48, 16, 56, 24, 50, 18, 58, 26,
        12, 44, 4, 36, 14, 46, 6, 38,
        60, 28, 52, 20, 62, 30, 54, 22,
        3, 35, 11, 43, 1, 33, 9, 41,
        51, 19, 59, 27, 49, 17, 57, 25,
        15, 47, 7, 39, 13, 45, 5, 37,
        63, 31, 55, 23, 61, 29, 53, 21
    };

    float getBayerValue(float2 uv, int size) {
        float2 cell = fract(uv / float(size)) * float(size);
        int2 pos = int2(cell);
        int index = pos.y * size + pos.x;
        if (size == 2) {
            return float(bayer2x2[index]) / 4.0;
        } else if (size == 4) {
            return float(bayer4x4[index]) / 16.0;
        } else if (size == 8) {
            return float(bayer8x8[index]) / 64.0;
        }
        return 0.0;
    }

    struct RasterizerData {
        float4 position [[position]];
        float2 uv;
    };

    vertex RasterizerData imageDitheringVertex(uint vertexID [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        float2 pos = positions[vertexID];
        RasterizerData out;
        out.position = float4(pos, 0.0, 1.0);
        // Metal clip → UV, origin top-left (matches MTKTextureLoader .originTopLeft).
        out.uv = float2((pos.x + 1.0) * 0.5, 1.0 - (pos.y + 1.0) * 0.5);
        return out;
    }

    fragment float4 imageDitheringFragment(
        RasterizerData in [[stage_in]],
        constant ImageDitheringUniforms &u [[buffer(0)]],
        texture2d<float> sourceTexture [[texture(0)]],
        sampler sourceSampler [[sampler(0)]]
    ) {
        // Preview/export always render into a target matching the source aspect 1:1.
        float pxSize = max(u.pxSize * max(u.pixelRatio, 1.0), 1.0);
        float2 fragCoord = in.uv * u.resolution;
        float2 pxSizeUV = fragCoord / pxSize;
        float2 canvasPixelizedUV = (floor(pxSizeUV) + 0.5) * pxSize;
        float2 imageUV = canvasPixelizedUV / u.resolution;
        float2 ditheringNoiseUV = canvasPixelizedUV;

        float4 image = sourceTexture.sample(sourceSampler, imageUV);

        int type = int(floor(u.type));
        float dithering = 0.0;

        float lum = dot(float3(0.2126, 0.7152, 0.0722), image.rgb);
        if (u.inverted > 0.5) {
            lum = 1.0 - lum;
        }

        if (type == 1) {
            dithering = step(hash21(ditheringNoiseUV), lum);
        } else if (type == 2) {
            dithering = getBayerValue(pxSizeUV, 2);
        } else if (type == 3) {
            dithering = getBayerValue(pxSizeUV, 4);
        } else {
            dithering = getBayerValue(pxSizeUV, 8);
        }

        float colorSteps = max(floor(u.colorSteps), 1.0);
        float3 color = float3(0.0);
        float opacity = 1.0;

        dithering -= 0.5;
        float brightness = clamp(lum + dithering / colorSteps, 0.0, 1.0);
        brightness = mix(0.0, brightness, image.a);
        float quantLum = floor(brightness * colorSteps + 0.5) / colorSteps;

        if (u.originalColors > 0.5) {
            float3 normColor = image.rgb / max(lum, 0.001);
            color = normColor * quantLum;
            float quantAlpha = floor(image.a * colorSteps + 0.5) / colorSteps;
            opacity = mix(quantLum, 1.0, quantAlpha);
        } else {
            float3 fgColor = u.colorFront.rgb * u.colorFront.a;
            float fgOpacity = u.colorFront.a;
            float3 bgColor = u.colorBack.rgb * u.colorBack.a;
            float bgOpacity = u.colorBack.a;
            float3 hlColor = u.colorHighlight.rgb * u.colorHighlight.a;
            float hlOpacity = u.colorHighlight.a;

            float hlMix = step(1.02 - 0.02 * u.colorSteps, brightness);
            fgColor = mix(fgColor, hlColor, hlMix);
            fgOpacity = mix(fgOpacity, hlOpacity, hlMix);

            color = fgColor * quantLum;
            opacity = fgOpacity * quantLum;
            color += bgColor * (1.0 - opacity);
            opacity += bgOpacity * (1.0 - opacity);
        }

        return float4(color, opacity);
    }
    """
}
