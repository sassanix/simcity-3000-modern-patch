// SimCity 3000 Unlimited - Custom Gamescope ReShade Shader Suite
// Self-contained (no ReShade.fxh include required).
//
// Techniques (select via --reshade-technique-idx N):
//   0: SC3K_CrispHD   - Contrast Adaptive Sharpening + 16-bit debanding + subtle vibrance/contrast (Recommended)
//   1: SC3K_Smooth2D  - Isometric-aware 2D edge smoothing + 16-bit debanding + subtle vibrance/contrast
//   2: SC3K_RetroCRT  - Subtle late-90s Trinitron-style CRT scanlines & phosphor warmth

#ifndef BUFFER_WIDTH
    #define BUFFER_WIDTH 3440
#endif
#ifndef BUFFER_HEIGHT
    #define BUFFER_HEIGHT 1440
#endif
#ifndef BUFFER_RCP_WIDTH
    #define BUFFER_RCP_WIDTH (1.0 / BUFFER_WIDTH)
#endif
#ifndef BUFFER_RCP_HEIGHT
    #define BUFFER_RCP_HEIGHT (1.0 / BUFFER_HEIGHT)
#endif

#define PIXEL_SIZE float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT)

// Tunable parameters (also ensures non-zero uniform buffer for Gamescope Vulkan)
uniform float SharpenStrength  = 0.55; // 0.0 to 1.0 (Technique 0)
uniform float DebandStrength   = 0.65; // 0.0 to 1.0 (Techniques 0 & 1)
uniform float VibranceAmount   = 0.14; // 0.0 to 0.4 (All techniques)
uniform float ContrastAmount   = 1.05; // 1.0 = neutral, 1.05 = gentle punch
uniform float SmoothStrength   = 0.45; // 0.0 to 0.7 (Technique 1)
uniform float ScanlineStrength = 0.09; // 0.0 to 0.25 (Technique 2)

texture BackBufferTex : COLOR;

sampler BackBuffer
{
    Texture = BackBufferTex;
    AddressU = CLAMP;
    AddressV = CLAMP;
    MinFilter = LINEAR;
    MagFilter = LINEAR;
};

void PostProcessVS(in uint id : SV_VertexID, out float4 position : SV_Position, out float2 texcoord : TEXCOORD)
{
    texcoord.x = (id == 2) ? 2.0 : 0.0;
    texcoord.y = (id == 1) ? 2.0 : 0.0;
    position = float4(texcoord * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
}

// ---------- Helpers ----------

float Luma(float3 c)
{
    return dot(c, float3(0.299, 0.587, 0.114));
}

float Hash12(float2 p)
{
    float3 p3 = frac(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.x + p3.y) * p3.z);
}

// Gentle 16-bit (RGB565) debanding: smooths water/terrain/sky banding
// while leaving crisp building outlines and UI text untouched.
float3 Deband16BitDelta(float2 uv, float2 px, float3 center, float strength)
{
    float2 pixelPos = uv * float2(BUFFER_WIDTH, BUFFER_HEIGHT);
    float angle = Hash12(pixelPos) * 6.2831853;
    float radius = 2.0 + Hash12(pixelPos + float2(17.3, 17.3)) * 3.0;
    float s = sin(angle);
    float c = cos(angle);
    float2 d1 = float2(c, s) * radius * px;
    float2 d2 = float2(-s, c) * radius * px;

    float3 s1 = tex2D(BackBuffer, uv + d1).rgb;
    float3 s2 = tex2D(BackBuffer, uv - d1).rgb;
    float3 s3 = tex2D(BackBuffer, uv + d2).rgb;
    float3 s4 = tex2D(BackBuffer, uv - d2).rgb;

    float3 avg = (s1 + s2 + s3 + s4) * 0.25;
    float3 diff = abs(center - avg);
    float maxDiff = max(diff.r, max(diff.g, diff.b));

    // Check opposite pairs so thin 1px lines/text are never blurred
    float3 mid1 = abs(center - (s1 + s2) * 0.5);
    float3 mid2 = abs(center - (s3 + s4) * 0.5);
    float maxMid = max(max(mid1.r, max(mid1.g, mid1.b)), max(mid2.r, max(mid2.g, mid2.b)));

    // RGB565 step is ~0.032 (R/B) and ~0.016 (G)
    float threshold = 0.038;
    float blend = (1.0 - smoothstep(threshold * 0.45, threshold, maxDiff)) *
                  (1.0 - smoothstep(threshold * 0.35, threshold * 0.85, maxMid));

    float dither = (Hash12(pixelPos + float2(53.7, 53.7)) - 0.5) / 255.0;
    return (avg - center) * (blend * strength) + float3(dither, dither, dither);
}

// AMD FidelityFX CAS-inspired contrast-adaptive sharpening (halo-free on UI text)
float3 AdaptiveSharpen(float2 uv, float2 px, float3 c, float strength)
{
    float3 n = tex2D(BackBuffer, uv + float2( 0.0, -px.y)).rgb;
    float3 s = tex2D(BackBuffer, uv + float2( 0.0,  px.y)).rgb;
    float3 w = tex2D(BackBuffer, uv + float2(-px.x,  0.0)).rgb;
    float3 e = tex2D(BackBuffer, uv + float2( px.x,  0.0)).rgb;

    float3 mn = min(c, min(min(n, s), min(w, e)));
    float3 mx = max(c, max(max(n, s), max(w, e)));

    float3 invMx = rcp(max(mx, float3(0.0001, 0.0001, 0.0001)));
    float3 amp = saturate(min(mn, float3(1.0, 1.0, 1.0) - mx) * invMx);
    amp = sqrt(amp);

    float peak = -1.0 / lerp(8.0, 5.0, saturate(strength));
    float3 wRGB = amp * peak;
    float3 rcpWeight = rcp(float3(1.0, 1.0, 1.0) + 4.0 * wRGB);

    return saturate((c + (n + s + w + e) * wRGB) * rcpWeight);
}

// Subtle vibrance & micro-contrast tuned for SC3000's 1999 daytime palette
float3 ColorPolish(float3 col, float vibrance, float contrast)
{
    col = saturate((col - 0.5) * contrast + 0.5);

    float l = Luma(col);
    float mx = max(col.r, max(col.g, col.b));
    float mn = min(col.r, min(col.g, col.b));
    float sat = mx - mn;
    float boost = vibrance * (1.0 - sat);
    col = lerp(float3(l, l, l), col, 1.0 + boost);

    return saturate(col);
}

// ---------- Technique 0: Crisp HD Remaster (Recommended) ----------

float4 PS_SC3K_CrispHD(float4 vpos : SV_Position, float2 texcoord : TEXCOORD) : SV_Target
{
    float3 raw = tex2D(BackBuffer, texcoord).rgb;
    float3 sharp = AdaptiveSharpen(texcoord, PIXEL_SIZE, raw, SharpenStrength);
    float3 debandDelta = Deband16BitDelta(texcoord, PIXEL_SIZE, raw, DebandStrength);
    float3 col = saturate(sharp + debandDelta);
    col = ColorPolish(col, VibranceAmount, ContrastAmount);
    return float4(col, 1.0);
}

// ---------- Technique 1: Smooth 2D Isometric Sprites ----------

float4 PS_SC3K_Smooth2D(float4 vpos : SV_Position, float2 texcoord : TEXCOORD) : SV_Target
{
    float2 px = PIXEL_SIZE;

    float3 c  = tex2D(BackBuffer, texcoord).rgb;
    float3 n  = tex2D(BackBuffer, texcoord + float2( 0.0, -px.y)).rgb;
    float3 s  = tex2D(BackBuffer, texcoord + float2( 0.0,  px.y)).rgb;
    float3 w  = tex2D(BackBuffer, texcoord + float2(-px.x,  0.0)).rgb;
    float3 e  = tex2D(BackBuffer, texcoord + float2( px.x,  0.0)).rgb;
    float3 nw = tex2D(BackBuffer, texcoord + float2(-px.x, -px.y)).rgb;
    float3 ne = tex2D(BackBuffer, texcoord + float2( px.x, -px.y)).rgb;
    float3 sw = tex2D(BackBuffer, texcoord + float2(-px.x,  px.y)).rgb;
    float3 se = tex2D(BackBuffer, texcoord + float2( px.x,  px.y)).rgb;

    float lC  = Luma(c);
    float lN  = Luma(n);
    float lS  = Luma(s);
    float lW  = Luma(w);
    float lE  = Luma(e);
    float lNW = Luma(nw);
    float lNE = Luma(ne);
    float lSW = Luma(sw);
    float lSE = Luma(se);

    float lMin = min(lC, min(min(lN, lS), min(lW, lE)));
    float lMax = max(lC, max(max(lN, lS), max(lW, lE)));
    float lRange = lMax - lMin;

    float3 smoothed = c;
    if (lRange > 0.045)
    {
        // Measure gradients along H, V, and both diagonals (isometric roofs & roads)
        float gradH  = abs(lW - lE);
        float gradV  = abs(lN - lS);
        float gradD1 = abs(lNW - lSE);
        float gradD2 = abs(lNE - lSW);

        // Blend along the direction of lowest gradient (along edges, never across them)
        float wH  = 1.0 / (gradH  * gradH  + 0.0025);
        float wV  = 1.0 / (gradV  * gradV  + 0.0025);
        float wD1 = 1.0 / (gradD1 * gradD1 + 0.0025);
        float wD2 = 1.0 / (gradD2 * gradD2 + 0.0025);

        float3 dirAvg = (
            (w + e)   * 0.5 * wH  +
            (n + s)   * 0.5 * wV  +
            (nw + se) * 0.5 * wD1 +
            (ne + sw) * 0.5 * wD2
        ) / (wH + wV + wD1 + wD2);

        // Protect sharp high-contrast bitmap UI text
        float textGuard = 1.0 - smoothstep(0.45, 0.78, lRange);
        float blendAmt = SmoothStrength * smoothstep(0.045, 0.16, lRange) * lerp(0.30, 1.0, textGuard);
        smoothed = lerp(c, dirAvg, blendAmt);
    }

    // Gentle local acutance so smoothed edges stay crisp, plus 16-bit debanding
    float3 cardAvg = (n + s + w + e) * 0.25;
    float3 col = saturate(smoothed + (smoothed - cardAvg) * 0.18 + Deband16BitDelta(texcoord, px, c, DebandStrength));
    col = ColorPolish(col, VibranceAmount, ContrastAmount);
    return float4(col, 1.0);
}

// ---------- Technique 2: Subtle Late-90s CRT ----------

float4 PS_SC3K_RetroCRT(float4 vpos : SV_Position, float2 texcoord : TEXCOORD) : SV_Target
{
    float2 px = PIXEL_SIZE;

    // Gentle horizontal phosphor blend
    float3 cL = tex2D(BackBuffer, texcoord - float2(px.x * 0.5, 0.0)).rgb;
    float3 c0 = tex2D(BackBuffer, texcoord).rgb;
    float3 cR = tex2D(BackBuffer, texcoord + float2(px.x * 0.5, 0.0)).rgb;
    float3 col = c0 * 0.60 + (cL + cR) * 0.20;

    // Subtle scanlines scaled cleanly for 1440p (every 2 output pixels)
    float scan = sin(texcoord.y * BUFFER_HEIGHT * 3.14159265);
    float scanMask = lerp(1.0 - ScanlineStrength, 1.0 + ScanlineStrength * 0.45, 0.5 + 0.5 * scan);

    // Subtle aperture grille (every 3 horizontal pixels)
    float grille = sin(texcoord.x * BUFFER_WIDTH * 2.0943951);
    float grilleMask = lerp(0.97, 1.02, 0.5 + 0.5 * grille);

    col = ColorPolish(col, VibranceAmount + 0.02, ContrastAmount + 0.01);
    col = saturate(col * scanMask * grilleMask);
    return float4(col, 1.0);
}

// ---------- Techniques ----------

technique SC3K_CrispHD
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_SC3K_CrispHD;
    }
}

technique SC3K_Smooth2D
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_SC3K_Smooth2D;
    }
}

technique SC3K_RetroCRT
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_SC3K_RetroCRT;
    }
}
