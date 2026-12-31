import Foundation

/// Runtime-compiled Metal shader source shared cleanly across macOS and iOS SwiftPM builds.
public enum PaperShaderSource {
    public struct PaperUniformsBuffer {
        public var viewportSize: SIMD2<Float>
        public var backingScale: Float
        public var textureKind: UInt32
        public var grainOpacity: Float
        public var _pad0: Float = 0
        public var _pad1: Float = 0
        public var _pad2: Float = 0
        public var stockTint: SIMD3<Float>
        public var lampStyle: UInt32
        public var lampIntensity: Float
        public var isDarkAppearance: Float
        public var seed: Float
        public var _pad3: Float = 0

        public init(
            viewportSize: SIMD2<Float>,
            backingScale: Float,
            textureKind: UInt32,
            grainOpacity: Float,
            stockTint: SIMD3<Float>,
            lampStyle: UInt32,
            lampIntensity: Float,
            isDarkAppearance: Float,
            seed: Float = 1.0
        ) {
            self.viewportSize = viewportSize
            self.backingScale = backingScale
            self.textureKind = textureKind
            self.grainOpacity = grainOpacity
            self.stockTint = stockTint
            self.lampStyle = lampStyle
            self.lampIntensity = lampIntensity
            self.isDarkAppearance = isDarkAppearance
            self.seed = seed
        }
    }

    /// Packed uniform layout matching Metal's alignment rules explicitly via flat float4 blocks.
    public struct PackedPaperUniforms {
        public var viewportAndScale: SIMD4<Float>   // xy = viewportSize, z = backingScale, w = textureKind
        public var grainAndTint: SIMD4<Float>       // x = grainOpacity, yzw = stockTint
        public var lampAndMode: SIMD4<Float>        // x = lampStyle, y = lampIntensity, z = isDarkAppearance, w = seed

        public init(
            viewportWidth: Float,
            viewportHeight: Float,
            backingScale: Float,
            textureKind: PaperTextureKind,
            grainOpacity: Float,
            lampStyle: DeskLampStyle,
            lampIntensity: Float,
            isDarkAppearance: Bool,
            seed: Float = 1.0
        ) {
            let tint = textureKind.stockTintRGB
            self.viewportAndScale = SIMD4<Float>(viewportWidth, viewportHeight, backingScale, Float(textureKind.shaderIndex))
            self.grainAndTint = SIMD4<Float>(grainOpacity, tint.0, tint.1, tint.2)
            self.lampAndMode = SIMD4<Float>(Float(lampStyle.shaderIndex), lampIntensity, isDarkAppearance ? 1.0 : 0.0, seed)
        }
    }

    public struct PackedArtUniforms {
        public var viewportAndStyle: SIMD4<Float>   // xy = viewportSize, z = artStyle, w = seed
        public var primaryAndPad: SIMD4<Float>      // xyz = primaryRGB, w = timePhase
        public var secondaryAndPad: SIMD4<Float>    // xyz = secondaryRGB, w = 0
        public var accentAndPad: SIMD4<Float>       // xyz = accentRGB, w = 0

        public init(viewportWidth: Float, viewportHeight: Float, piece: ArtworkPiece, timePhase: Float = 0.0) {
            self.viewportAndStyle = SIMD4<Float>(viewportWidth, viewportHeight, Float(piece.style.shaderIndex), piece.seed)
            let p = piece.palettePrimary
            let s = piece.paletteSecondary
            let a = piece.paletteAccent
            self.primaryAndPad = SIMD4<Float>(p[0], p[1], p[2], timePhase)
            self.secondaryAndPad = SIMD4<Float>(s[0], s[1], s[2], 0)
            self.accentAndPad = SIMD4<Float>(a[0], a[1], a[2], 0)
        }
    }

    /// Embedded MSL source using guaranteed 16-byte-aligned `float4` uniform blocks (zero struct-packing drift between Swift and Metal).
    public static let metalSource: String = """
    #include <metal_stdlib>
    using namespace metal;

    struct PackedPaperUniforms {
        float4 viewportAndScale; // xy = viewportSize, z = backingScale, w = textureKind
        float4 grainAndTint;     // x = grainOpacity, yzw = stockTint
        float4 lampAndMode;      // x = lampStyle, y = lampIntensity, z = isDarkAppearance, w = seed
    };

    struct PackedArtUniforms {
        float4 viewportAndStyle; // xy = viewportSize, z = artStyle, w = seed
        float4 primaryAndPad;    // xyz = primaryRGB, w = timePhase
        float4 secondaryAndPad;  // xyz = secondaryRGB, w = 0
        float4 accentAndPad;     // xyz = accentRGB, w = 0
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut flatpage_fullscreen_vertex(uint vid [[vertex_id]]) {
        float2 pos[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.position = float4(pos[vid], 0.0, 1.0);
        out.uv = (pos[vid] + 1.0) * 0.5;
        out.uv.y = 1.0 - out.uv.y;
        return out;
    }

    static inline float hash12(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }

    static inline float valueNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash12(i + float2(0.0, 0.0));
        float b = hash12(i + float2(1.0, 0.0));
        float c = hash12(i + float2(0.0, 1.0));
        float d = hash12(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    static inline float fbm3(float2 p) {
        float v = 0.0;
        float a = 0.5;
        float2x2 rot = float2x2(0.80, 0.60, -0.60, 0.80);
        for (int i = 0; i < 3; i++) {
            v += a * valueNoise(p);
            p = rot * p * 2.03 + float2(17.1, 31.7);
            a *= 0.5;
        }
        return v;
    }

    static inline float samplePaperTexture(uint kind, float2 px, float scale, float seed) {
        float2 pt = px / max(scale, 1.0);
        float fine = hash12(floor(px) + seed * 19.7) - 0.5;

        switch (kind) {
            case 0: { // Classic Matte
                float micro = (hash12(floor(px * 0.85) + 7.3) - 0.5) * 0.72;
                float cloud = (valueNoise(pt * 0.045) - 0.5) * 0.28;
                return clamp((fine * 0.60 + micro + cloud) * 1.15, -1.0, 1.0);
            }
            case 1: { // Cotton Paper
                float f1 = valueNoise(float2(pt.x * 0.65, pt.y * 0.14)) - 0.5;
                float f2 = valueNoise(float2(pt.x * 0.13, pt.y * 0.62)) - 0.5;
                float tooth = (valueNoise(pt * 0.35) - 0.5) * 0.5;
                return clamp((fine * 0.55 + (f1 + f2) * 0.55 + tooth) * 1.1, -1.0, 1.0);
            }
            case 2: { // Whisper Weave
                float warp = sin(pt.x * 2.2 + valueNoise(pt * 0.15) * 1.4) * 0.32;
                float weft = sin(pt.y * 2.2 + valueNoise(pt * 0.15 + 41.0) * 1.4) * 0.32;
                float checker = sin((pt.x + pt.y) * 1.1) * 0.14;
                return clamp(fine * 0.38 + (warp + weft) * 0.55 + checker, -1.0, 1.0);
            }
            case 3: { // Sunbaked Parchment
                float mottle = (fbm3(pt * 0.018) - 0.5) * 0.85;
                float grain = (valueNoise(pt * 0.42) - 0.5) * 0.65;
                return clamp(fine * 0.45 + mottle + grain, -1.0, 1.0);
            }
            case 4: { // Saddle Linen
                float wx = sin(pt.x * 1.35 + valueNoise(pt * 0.08) * 1.8);
                float wy = sin(pt.y * 1.35 + valueNoise(pt * 0.08 + 19.0) * 1.8);
                float weave = mix(wx, wy, step(0.0, sin((pt.x - pt.y) * 0.675))) * 0.48;
                float fiber = (valueNoise(pt * 0.25) - 0.5) * 0.45;
                return clamp(fine * 0.35 + weave + fiber, -1.0, 1.0);
            }
            case 5: { // Painter's Press
                float ridgeA = abs(valueNoise(pt * 0.22) - 0.5) * 2.0;
                float ridgeB = abs(valueNoise(pt * 0.48 + 13.7) - 0.5) * 2.0;
                float tooth = (0.55 - (ridgeA * 0.65 + ridgeB * 0.35)) * 1.15;
                return clamp(fine * 0.40 + tooth, -1.0, 1.0);
            }
            case 6: { // Mulberry Veil
                float2 q = float2(fbm3(pt * 0.03), fbm3(pt * 0.03 + 9.2));
                float strand = abs(sin((pt.x * 0.09 + q.x * 3.8) + (pt.y * 0.06 + q.y * 3.2)));
                float silk = smoothstep(0.86, 0.99, strand) * 0.65 - 0.15;
                float veil = (valueNoise(pt * 0.06) - 0.5) * 0.45;
                return clamp(fine * 0.30 + silk + veil, -1.0, 1.0);
            }
            case 7: { // Vellum Mist
                float mist = (fbm3(pt * 0.012) - 0.5) * 0.65;
                float frost = (valueNoise(pt * 0.55) - 0.5) * 0.38;
                return clamp(fine * 0.32 + mist + frost, -1.0, 1.0);
            }
            case 8: { // Monastic Felt
                float f1 = valueNoise(pt * 0.72 + float2(3.1, 7.4)) - 0.5;
                float f2 = valueNoise(pt * 1.35 + float2(11.9, 2.3)) - 0.5;
                float cloud = (fbm3(pt * 0.025) - 0.5) * 0.55;
                return clamp(fine * 0.55 + f1 * 0.55 + f2 * 0.45 + cloud, -1.0, 1.0);
            }
            case 9: { // Carbon Ledger
                float spacingY = 28.0;
                float spacingX = 112.0;
                float distY = abs(fract(pt.y / spacingY) - 0.5) * spacingY;
                float distX = abs(fract(pt.x / spacingX) - 0.5) * spacingX;
                float hRule = 1.0 - smoothstep(0.0, 0.65, distY);
                float vRule = (1.0 - smoothstep(0.0, 0.65, distX)) * 0.35;
                float rules = -(hRule * 0.52 + vRule * 0.40);
                float graphite = (valueNoise(pt * 0.45) - 0.5) * 0.36;
                return clamp(fine * 0.40 + graphite + rules, -1.0, 1.0);
            }
            default:
                return fine;
        }
    }

    static inline float4 computeDeskLamp(uint style, float intensity, float2 uv) {
        if (style == 0 || intensity <= 0.001) {
            return float4(0.0);
        }

        float2 p = uv;
        float3 lampColor = float3(1.0, 0.86, 0.66);
        float3 shadeColor = float3(0.06, 0.04, 0.03);
        float lit = 1.0;
        float warmBoost = 0.0;

        switch (style) {
            case 1: { // Soft Candlelight
                float d = length((p - float2(0.5, 0.78)) * float2(1.15, 0.95));
                lit = smoothstep(1.05, 0.15, d);
                lampColor = float3(1.0, 0.76, 0.44);
                shadeColor = float3(0.07, 0.04, 0.02);
                warmBoost = 0.12 * lit;
                break;
            }
            case 2: { // Midnight Oil
                float d = length((p - float2(0.26, 0.24)) * float2(0.95, 1.15));
                lit = smoothstep(1.12, 0.10, d);
                lampColor = float3(1.0, 0.84, 0.56);
                shadeColor = float3(0.03, 0.03, 0.05);
                warmBoost = 0.10 * lit;
                break;
            }
            case 3: { // Nook Lantern
                float d = length((p - float2(0.5, 0.46)) * float2(1.05, 1.0));
                lit = smoothstep(0.98, 0.12, d);
                lampColor = float3(1.0, 0.80, 0.52);
                shadeColor = float3(0.08, 0.05, 0.03);
                warmBoost = 0.11 * lit;
                break;
            }
            case 4: { // Gallery Spot
                float d = length((p - float2(0.5, 0.45)) * float2(1.1, 1.1));
                lit = smoothstep(0.92, 0.18, d);
                lampColor = float3(0.98, 0.95, 0.88);
                shadeColor = float3(0.05, 0.05, 0.06);
                warmBoost = 0.05 * lit;
                break;
            }
            case 5: { // Golden Hour
                float diag = clamp(1.0 - (p.x * 0.55 + p.y * 0.65), 0.0, 1.0);
                lit = smoothstep(0.0, 0.95, diag);
                lampColor = float3(1.0, 0.72, 0.38);
                shadeColor = float3(0.09, 0.05, 0.06);
                warmBoost = 0.14 * lit;
                break;
            }
            case 6: { // Quiet Aurora
                float band = exp(-pow((p.y - 0.22 - 0.05 * sin(p.x * 4.2)) * 3.2, 2.0));
                lit = clamp(0.42 + band * 0.58, 0.0, 1.0);
                lampColor = mix(float3(0.55, 0.78, 0.72), float3(0.62, 0.68, 0.88), p.x);
                shadeColor = float3(0.03, 0.05, 0.07);
                warmBoost = 0.09 * band;
                break;
            }
            default:
                break;
        }

        float edgeShade = (1.0 - lit) * 0.34 * intensity;
        float warmAlpha = warmBoost * intensity;
        float outAlpha = clamp(edgeShade + warmAlpha, 0.0, 0.45);
        float3 outRGB = mix(shadeColor, lampColor, warmAlpha / max(outAlpha, 0.0001));
        return float4(outRGB, outAlpha);
    }

    fragment float4 flatpage_paper_fragment(
        VertexOut in [[stage_in]],
        constant PackedPaperUniforms &u [[buffer(0)]]
    ) {
        float2 px = in.position.xy;
        float scale = u.viewportAndScale.z;
        uint kind = uint(u.viewportAndScale.w + 0.5);
        float grainOpacity = u.grainAndTint.x;
        float3 stockTint = u.grainAndTint.yzw;
        uint lampStyle = uint(u.lampAndMode.x + 0.5);
        float lampIntensity = u.lampAndMode.y;
        float isDark = u.lampAndMode.z;
        float seed = u.lampAndMode.w;

        float relief = samplePaperTexture(kind, px, scale, seed);
        float baseLuminance = mix(0.88, 0.42, isDark);
        float fiberShade = clamp(baseLuminance + relief * 0.22, 0.0, 1.0);
        float3 paperRGB = fiberShade * stockTint;
        float paperAlpha = clamp(grainOpacity, 0.0, 0.40);

        float4 lamp = computeDeskLamp(lampStyle, lampIntensity, in.uv);

        float outA = lamp.a + paperAlpha * (1.0 - lamp.a);
        float3 outRGB = outA > 0.0001
            ? (lamp.rgb * lamp.a + paperRGB * paperAlpha * (1.0 - lamp.a)) / outA
            : float3(0.0);

        return float4(outRGB * outA, outA);
    }

    fragment float4 flatpage_art_fragment(
        VertexOut in [[stage_in]],
        constant PackedArtUniforms &u [[buffer(0)]]
    ) {
        float2 uv = in.uv;
        float2 vp = u.viewportAndStyle.xy;
        uint artStyle = uint(u.viewportAndStyle.z + 0.5);
        float s = u.viewportAndStyle.w;
        float3 c1 = u.primaryAndPad.xyz;
        float3 c2 = u.secondaryAndPad.xyz;
        float3 c3 = u.accentAndPad.xyz;

        float aspect = vp.x / max(vp.y, 1.0);
        float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
        float3 col = c1;

        switch (artStyle) {
            case 0: { // Post-Impressionism
                float horizon = 0.56 + 0.025 * sin(uv.x * 5.0 + s);
                float swirl = fbm3(uv * 4.5 + float2(s, s * 1.3));
                float stroke = valueNoise(float2(uv.x * 42.0 + swirl * 6.0, uv.y * 120.0 + sin(uv.x * 18.0) * 3.0));
                if (uv.y < horizon) {
                    float grad = smoothstep(0.0, horizon, uv.y);
                    col = mix(c1, c2, grad * 0.8 + swirl * 0.35);
                    for (int i = 0; i < 4; i++) {
                        float fi = float(i);
                        float2 starPos = float2(fract(0.18 + fi * 0.23 + s * 0.07), 0.14 + fract(fi * 0.31 + s * 0.11) * 0.28);
                        float d = length((uv - starPos) * float2(aspect, 1.0));
                        float halo = exp(-d * 18.0) + 0.35 * exp(-abs(d - 0.045) * 45.0);
                        col = mix(col, c3, clamp(halo * 0.9, 0.0, 1.0));
                    }
                } else {
                    float waterGrad = smoothstep(horizon, 1.0, uv.y);
                    float ripple = sin(uv.y * 110.0 + swirl * 10.0) * 0.5 + 0.5;
                    col = mix(c2 * 0.7, c1 * 0.65, waterGrad);
                    float shimmer = exp(-abs(uv.x - (0.35 + 0.3 * fract(s))) * 9.0) * ripple;
                    col = mix(col, c3, clamp(shimmer * 0.75, 0.0, 0.85));
                }
                col *= (0.90 + stroke * 0.20);
                break;
            }
            case 1: { // Pastoral Landscapes
                float sky = smoothstep(0.0, 0.65, uv.y);
                col = mix(c2, c3, sky * 0.65);
                float sunD = length((uv - float2(0.68, 0.28)) * float2(aspect, 1.0));
                col = mix(col, mix(c3, float3(1.0), 0.35), exp(-sunD * 4.5) * 0.45);
                for (int i = 0; i < 4; i++) {
                    float fi = float(i);
                    float baseH = 0.44 + fi * 0.11;
                    float ridge = baseH + 0.07 * sin(uv.x * (2.6 + fi * 1.1) + s + fi * 2.1)
                                + 0.03 * fbm3(float2(uv.x * 5.0 + s, fi * 3.7));
                    float mask = smoothstep(ridge - 0.008, ridge + 0.008, uv.y);
                    float3 hillCol = mix(c2 * 0.9, c1 * (0.55 + 0.12 * fi), fi / 3.0);
                    col = mix(col, hillCol, mask);
                }
                break;
            }
            case 2: { // Classical & Asian
                col = c1 + (fbm3(uv * 3.5 + s) - 0.5) * 0.06;
                for (int i = 0; i < 3; i++) {
                    float fi = float(i);
                    float peak = 0.42 + fi * 0.15 - 0.16 * exp(-pow((uv.x - (0.3 + fi * 0.22)) * 3.5, 2.0))
                               + 0.04 * fbm3(float2(uv.x * 8.0 + s, fi * 4.0));
                    float mist = smoothstep(peak + 0.18, peak, uv.y);
                    float ink = smoothstep(peak - 0.006, peak + 0.006, uv.y) * mist;
                    col = mix(col, c2, ink * (0.32 + fi * 0.24));
                }
                float moonD = length((uv - float2(0.74, 0.24)) * float2(aspect, 1.0));
                col = mix(col, mix(c1, float3(1.0), 0.5), smoothstep(0.085, 0.080, moonD) * 0.65);
                float2 sealPos = abs(uv - float2(0.86, 0.84));
                float seal = step(sealPos.x, 0.014) * step(sealPos.y, 0.022);
                col = mix(col, c3, seal * 0.85);
                break;
            }
            case 3: { // Mid-Century & Abstract
                col = c1;
                float block1 = smoothstep(0.14, 0.18, uv.x) * smoothstep(0.86, 0.82, uv.x)
                             * smoothstep(0.12, 0.16, uv.y) * smoothstep(0.56, 0.52, uv.y);
                float block2 = smoothstep(0.14, 0.18, uv.x) * smoothstep(0.86, 0.82, uv.x)
                             * smoothstep(0.58, 0.62, uv.y) * smoothstep(0.88, 0.84, uv.y);
                float feather = (fbm3(uv * 9.0 + s) - 0.5) * 0.08;
                col = mix(col, c2, clamp(block1 + feather * block1, 0.0, 1.0));
                col = mix(col, c3, clamp(block2 + feather * block2, 0.0, 1.0));
                float arcD = length(p - float2(0.08 * sin(s), -0.05));
                float circle = smoothstep(0.24, 0.235, arcD) * smoothstep(0.14, 0.145, arcD);
                col = mix(col, mix(c1, c3, 0.5), circle * 0.72);
                break;
            }
            case 4: { // Retro Cosmic
                col = mix(c1, c1 * 1.45 + c2 * 0.15, uv.y);
                float starCell = hash12(floor(uv * 95.0 + s));
                float star = smoothstep(0.992, 0.999, starCell);
                col += c3 * star * 0.75;
                float2 rp = float2(p.x * 0.75 + p.y * 0.35, -p.x * 0.35 + p.y * 1.65);
                float ringDist = abs(length(rp) - 0.32);
                float ring = smoothstep(0.018, 0.004, ringDist);
                float planetD = length(p);
                float planet = smoothstep(0.22, 0.215, planetD);
                float shade = clamp(dot(normalize(float3(p, sqrt(max(0.048 - dot(p, p), 0.0)))), normalize(float3(-0.6, -0.5, 0.65))), 0.0, 1.0);
                float3 planetCol = mix(c1 * 0.7, c2, shade) + c3 * pow(shade, 3.0) * 0.35;
                col = mix(col, c3, ring * 0.65 * step(0.0, -rp.y));
                col = mix(col, planetCol, planet);
                col = mix(col, c3, ring * 0.85 * step(0.0, rp.y));
                break;
            }
            default:
                break;
        }

        float tooth = (hash12(floor(in.position.xy) + s * 7.0) - 0.5) * 0.045
                    + (valueNoise(in.position.xy * 0.18) - 0.5) * 0.03;
        col = clamp(col + tooth, 0.0, 1.0);
        return float4(col, 1.0);
    }
    """
}
