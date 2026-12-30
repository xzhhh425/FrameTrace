// All scenery is rendered locally. No source video, stock images, or fonts.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <string>
#include <vector>
using namespace std;
constexpr int W = 1280, H = 720;
struct Ink {
    double r, g, b, a;
    Ink(int rgb = 0, double alpha = 1)
        : r((rgb >> 16) / 255.), g(((rgb >> 8) & 255) / 255.), b((rgb & 255) / 255.), a(alpha) {}
    Ink(double r, double g, double b, double a) : r(r), g(g), b(b), a(a) {}
    Ink mix(Ink c, double p) const {
        p = clamp(p, 0., 1.);
        return {r + (c.r - r) * p, g + (c.g - g) * p, b + (c.b - b) * p, a + (c.a - a) * p};
    }
    Ink opacity(double v) const { return {r, g, b, v}; }
};
static mt19937 rng(1209);
double rnd(double low = 0, double high = 1) {
    return low + (high - low) * generate_canonical<double, 24>(rng);
}
double hash2(int x, int y) {
    uint32_t v = uint32_t(x) * 0x6e624eb7u + uint32_t(y) * 0x7383ed49u;
    v = (v ^ (v >> 15)) * 0x2c1b3c6dU;
    v = (v ^ (v >> 12)) * 0x297a2d39U;
    return double(v ^ (v >> 15)) / 4294967295. - .5;
}
double noise(double x, double y) {
    int ix = floor(x), iy = floor(y);
    x -= ix;
    y -= iy;
    x = x * x * (3 - 2 * x);
    y = y * y * (3 - 2 * y);
    return (1 - y) * ((1 - x) * hash2(ix, iy) + x * hash2(ix + 1, iy)) +
           y * ((1 - x) * hash2(ix, iy + 1) + x * hash2(ix + 1, iy + 1));
}
double fractal(double x, double y, int n = 6) {
    double d = 0, t = 1;
    for (int i = 0; i < n; i++) {
        d += t * noise(x, y);
        x = x * 2.09 + 1.51;
        y = y * 2.11 + 1.61;
        t *= .53;
    }
    return d;
}
CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
struct Surface {
    int w, h, s;
    vector<uint8_t> bytes;
    CGContextRef cg;
    Surface(int w, int h, int scale = 1) : w(w), h(h), s(scale), bytes(w * h * s * s * 4) {
        cg = CGBitmapContextCreate(bytes.data(), w * s, h * s, 8, w * s * 4, srgb,
                                   kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextTranslateCTM(cg, 0, h * s);
        CGContextScaleCTM(cg, s, -s);
        CGContextSetLineCap(cg, kCGLineCapRound);
        CGContextSetLineJoin(cg, kCGLineJoinRound);
    }
    ~Surface() { CGContextRelease(cg); }
    void pixel(int x, int y, Ink c) {
        auto p = &bytes[(y * w * s + x) * 4];
        p[0] = clamp(c.r, 0., 1.) * 255 + .5;
        p[1] = clamp(c.g, 0., 1.) * 255 + .5;
        p[2] = clamp(c.b, 0., 1.) * 255 + .5;
        p[3] = 255;
    }
    void fill(Ink c) { CGContextSetRGBFillColor(cg, c.r, c.g, c.b, c.a); }
    void poly(Ink c, initializer_list<CGPoint> pts) {
        fill(c);
        CGContextBeginPath(cg);
        CGContextAddLines(cg, pts.begin(), pts.size());
        CGContextClosePath(cg);
        CGContextFillPath(cg);
    }
    void line(Ink c, double width, initializer_list<CGPoint> pts) {
        CGContextSetRGBStrokeColor(cg, c.r, c.g, c.b, c.a);
        CGContextSetLineWidth(cg, width);
        CGContextBeginPath(cg);
        CGContextAddLines(cg, pts.begin(), pts.size());
        CGContextStrokePath(cg);
    }
    void rect(Ink c, double x, double y, double w, double h, double r = 0) {
        fill(c);
        CGRect box = {{x, y}, {w, h}};
        if (!r) {
            CGContextFillRect(cg, box);
            return;
        }
        auto path = CGPathCreateWithRoundedRect(box, r, r, NULL);
        CGContextAddPath(cg, path);
        CGContextFillPath(cg);
        CGPathRelease(path);
    }
    void oval(Ink c, double x, double y, double rx, double ry) {
        fill(c);
        CGContextFillEllipseInRect(cg, {{x - rx, y - ry}, {rx * 2, ry * 2}});
    }
    void draw(CGImageRef image, double x, double y) {
        double width = CGImageGetWidth(image) / 2., height = CGImageGetHeight(image) / 2.;
        CGContextSaveGState(cg);
        CGContextTranslateCTM(cg, x, y + height);
        CGContextScaleCTM(cg, 1, -1);
        CGContextDrawImage(cg, {{0, 0}, {width, height}}, image);
        CGContextRestoreGState(cg);
    }
    CGImageRef image() { return CGBitmapContextCreateImage(cg); }
    void png(const char *file) {
        auto path = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)file, strlen(file), false);
        auto dest = CGImageDestinationCreateWithURL(path, CFSTR("public.png"), 1, NULL);
        auto im = image();
        CGImageDestinationAddImage(dest, im, NULL);
        CGImageDestinationFinalize(dest);
        CFRelease(dest);
        CFRelease(path);
        CGImageRelease(im);
    }
};
constexpr double sun = 923, skyY = 214;
CGImageRef horizon() {
    Surface p(W, H, 2);
    for (int j = 0; j < H * 2; j++)
        for (int i = 0; i < W * 2; i++) {
            double x = i / 2., y = j / 2., r = hypot(x - sun, y - skyY);
            Ink c = Ink(0x596a96).mix(0xf49582, pow(clamp(y / 225., 0., 1.), .8));
            c = c.mix(0xffda93, (y - 126) / 270).mix(0xffb265, exp(-r / 340));
            double u = fractal(x / 145. + 8, y / 22. + 21), v = fractal(x / 240., y / 62. + 8);
            double cover = clamp((u * .8 + v * .59 + .05) * 2., 0., 1.);
            Ink cloud = Ink(0x876486).mix(0xff9970, y / 300).mix(0xffc183, clamp((u + v * .3 + .09) * 2, 0., 1.));
            c = c.mix(cloud, cover * .75).mix(0xffde8e, exp(-r / 215.) * .99);
            c = c.mix(0xffeba8, exp(-r / 78.) * 1.5).mix(0xfff3bb, clamp(53. - r, 0., 1.));
            if (y > skyY + 11 && u > .04) c = c.mix(0xffcd78, clamp((u - .04) * 4, 0., .7));
            p.pixel(i, j, c);
        }
    for (int k = 0; k < 72; k++) {
        double x = rnd(0, W), y = rnd(80, 298), a = rnd(11, 130);
        p.poly(Ink(0xffefb4, rnd(.09, .42)),
               {{x - a, y + 1}, {x, y - 1}, {x + a * .6, y - 3}, {x + a, y - 2}, {x + 2, y + .4}});
    }
    return p.image();
}
double profile(double x, const vector<CGPoint> &pts) {
    if (x <= pts.front().x) return pts.front().y;
    for (int i = 1; i < (int)pts.size(); i++)
        if (x < pts[i].x) {
            auto a = pts[i - 1], b = pts[i];
            return a.y + (x - a.x) * (b.y - a.y) / (b.x - a.x);
        }
    return pts.back().y;
}
// A rough 3D height field projected from back to front. Its gradients light the snow.
CGImageRef ridge(int layer) {
    vector<CGPoint> pts;
    const int width = W + 140;
    if (!layer)
        pts = {{0, 320},   {310, 250}, {580, 331},  {652, 244},  {693, 261},  {762, 220},  {806, 277},
               {876, 251}, {940, 314}, {1020, 250}, {1084, 268}, {1190, 163}, {1270, 224}, {1390, 128}};
    else
        pts = {{0, 248},    {53, 224},   {90, 253},   {142, 203},  {184, 181},  {222, 201},  {273, 137},
               {301, 150},  {362, 83},   {389, 129},  {413, 117},  {446, 177},  {470, 161},  {560, 257},
               {614, 238},  {673, 306},  {751, 319},  {867, 407},  {969, 380},  {1030, 324}, {1078, 292},
               {1124, 325}, {1216, 232}, {1250, 257}, {1300, 207}, {1360, 235}, {1440, 141}};
    Surface p(width, H, 2);
    double id = 31.1 * layer;
    vector<double> last(width * 2, 800.);
    vector<double> base(width * 2);
    for (int i = 0; i < width * 2; i++) {
        double x = i / 2.;
        base[i] = profile(x, pts) + fractal(x / 56, id) * 23 + fractal(x / 14, id + 1) * 8;
    }
    for (int j = 0; j < 630; j++) {
        double z = j * .68, prev = 0;
        for (int i = 0; i < width * 2; i++) {
            double x = i / 2.,
                   q = x + z * .27 + sin(x / 100.) * z * .31 + fractal(x / 142. + 8, z / 139. + id) * min(33., z * .23);
            double v = fractal(q / 72. + id, z / 89.), u = fractal((q - .44 * z) / 12. + 23, z / 29. + id);
            auto edge = [&](double t) {
                double u = clamp(t * 2, 0., width * 2 - 1.01);
                int k = int(u);
                return base[k] * (1. - u + k) + base[k + 1] * (u - k);
            };
            double ground = edge(q) + z + v * min(46., z * .54) + u * min(10., z * .18);
            double slope = ground - prev;
            prev = ground;
            double grad = ground - last[i], y0 = j == 0 ? ground - 1 : last[i];
            last[i] = ground;
            if (ground < y0 || ground > H) continue;
            double large = (edge(q + 16) - edge(q - 16)) / 45., small = (edge(q + 4) - edge(q - 4)) / 28.;
            double light = (slope + .42 * v) / (.85 + abs(grad) + abs(slope)) * .28 + large * .54 + small * .88 +
                           v * .28 + u * .12;
            double snowline = (layer ? 242 : 302) + v * 98 + u * 36 + noise(x / 69., id) * 75;
            double snow = clamp((snowline - ground) / 24. + light * 2. + .2, 0., 1.);
            Ink cold = layer ? Ink(0x292c53) : Ink(0xa65e68);
            cold = cold.mix(layer ? 0x857ca1 : 0xf69a81, snow * .96);
            Ink warm = Ink(0xce6056).mix(0xffba75, .24 + light).mix(0xffedac, snow * .89);
            Ink rock = cold.mix(warm, clamp((light - .035) * 5., 0., 1.)).mix(0xff8566, clamp(v * .33, 0., .32));
            double mist = clamp((ground - 138.) / 360., 0., 1.);
            rock = rock.mix(0xffad77, mist * mist * 1.21 + (!layer ? .22 : 0))
                       .mix(0xffcc79, exp(-hypot(x - sun - 30, ground - skyY) / 190.) * .84);
            for (int dy = max(0, int(floor(y0 * 2))); dy <= min(int(ground * 2), H * 2 - 1); dy++)
                p.pixel(i, dy, rock);
        }
    }
    return p.image();
}
void fir(Surface &p, double x, double bottom, double h, Ink base, Ink lit) {
    double y = bottom - h, lean = rnd(-.032, .032) * h, spread = rnd(.105, .23), bark = max(.3, .014 * h);
    p.line(base, bark, {{x, bottom}, {x + lean, y}});
    int branches = int(clamp(h * .21, 7., 65.));
    for (int k = 0; k < branches; k++) {
        double t = rnd(.03, 1.), mid = x + lean * (1 - t), len = h * spread * t * rnd(.46, 1.2), py = y + h * t;
        for (double side : {-1., 1.}) {
            double tip = mid + len * side * rnd(.65, 1.15), dy = h * rnd(.02, .08);
            Ink color = side > 0 ? base.mix(lit, rnd(0, .44)) : base;
            p.poly(
                color,
                {{mid, py - h * .09}, {tip, py + dy}, {mid + (tip - mid) * .48, py + dy * .64}, {mid, py + dy + .5}});
            if (h > 70)
                for (int q = 0; q < 7; q++) {
                    double r = rnd(.15, 1.), hx = mid + (tip - mid) * r, hy = py + dy * r;
                    p.poly(
                        color,
                        {{mid, py - .025 * h}, {hx, hy}, {hx + side * h * rnd(.007, .034), hy - h * rnd(-.016, .03)}});
                }
        }
    }
}
CGImageRef woods(int k) {
    vector<vector<CGPoint>> profiles = {
        {{0, 298},
         {140, 334},
         {230, 401},
         {288, 377},
         {403, 436},
         {534, 425},
         {785, 495},
         {921, 441},
         {1010, 402},
         {1105, 407},
         {1230, 320},
         {1430, 269}},
        {{0, 322},
         {139, 403},
         {252, 452},
         {390, 445},
         {594, 512},
         {795, 551},
         {958, 471},
         {1140, 442},
         {1370, 355},
         {1540, 350}},
        {{0, 379}, {160, 451}, {284, 518}, {492, 555}, {664, 627}, {937, 645}, {1108, 531}, {1378, 413}, {1600, 376}},
        {{0, 479}, {226, 541}, {450, 610}, {805, 742}, {1000, 707}, {1267, 586}, {1640, 453}, {1880, 356}},
        {{0, 483}, {275, 619}, {501, 725}, {792, 817}, {1035, 898}, {1400, 710}, {1920, 495}, {2260, 574}}};
    Ink colors[] = {0x854e62, 0x4b3d55, 0x213348, 0x0e2536, 0x071924};
    Ink base = colors[k], sunlit = k < 2 ? 0xf7a06c : 0x91575a;
    int width[] = {1400, 1480, 1610, 1920, 2290};
    double tree[] = {6, 13, 30, 64, 170}, freq[] = {.7, 1.4, 2.7, 5., 12.};
    Surface p(width[k], H, 2);
    auto top = [&](double x) { return profile(x, profiles[k]) + fractal(x / (65. + k * 11), k + 16) * 27; };
    for (int i = 0; i < 2 * width[k]; i++) {
        double x = i / 2., y0 = top(x);
        for (int j = int(y0 * 2); j < 2 * H; j++) {
            double y = j / 2.;
            double glow = exp(-hypot(x - 886 - 17 * k, y - 400) / 231.) * (.84 - k * .17);
            double fog = clamp((y - y0) / (108. + k * 11), 0., 1.) * (k >= 3 ? .04 : .48);
            Ink c = base.mix(sunlit, glow * .98 + fog);
            if (k == 0 && y >= 473) {
                double wave = noise(x * .04, y * 1.3) * 14;
                double light = exp(-fabs(x + wave - sun) * .007);
                c = Ink(0x70647e).mix(0xffad75, .38 + light * .49 + wave * .025);
                if (light > .62 && wave > -.1) c = c.mix(0xffdc82, light * .95);
            }
            p.pixel(i, j, c);
        }
    }
    for (double x = 0; x < width[k]; x += rnd(.45, 1.65) * freq[k]) {
        double y = top(x), h = tree[k] * rnd(.34, 1.43);
        if (k == 4 && rnd() < .11) h *= 1.67;
        double glow = exp(-hypot(x - 886 - 17 * k, y - 400) / 231.) * (.84 - k * .17);
        fir(p, x, y + h * .2, h, base.mix(sunlit, glow + rnd(-.03, .05)), sunlit);
    }
    return p.image();
}
double lineY(double x) {
    return 63. + x * .052 + 28. * sin(x / W * 3.14159265);
}
CGImageRef cabin() {
    Surface p(310, 312, 3);
    auto glass = [&](double x, double w) {
        p.rect(0x181f32, x - 2, 106, w + 4, 89, 6);
        p.rect(0x406475, x, 108, w, 83, 4);
        p.rect(0x223448, x, 108, w, 27, 3);
        p.poly(0x2b475c, {{x, 125}, {x + w, 139}, {x + w, 163}, {x, 151}});
        p.poly(Ink(0x9ab1ae, .43), {{x, 184}, {x + w * .6, 111}, {x + w * .86, 111}, {x + .20 * w, 189}});
        p.rect(0xe09760, x + 1, 108, w - 2, 2);
        p.poly(0x1a2535, {{x, 186}, {x + w * .19, 173}, {x + w * .45, 178}, {x + w, 155}, {x + w, 191}, {x, 191}});
        p.rect(0x131e30, x, 170, w, 3);
    };
    Ink iron = 0x172134, plum = 0x482636;
    p.line(iron, 9, {{179, 6}, {179, 28}, {146, 44}, {146, 88}});
    p.line(0xbf6a54, 2, {{183, 6}, {183, 30}, {150, 46}, {150, 89}});
    p.line(iron, 4, {{176, 6}, {176, 22}, {123, 46}, {123, 91}});
    p.rect(iron, 100, 0, 115, 8, 3);
    for (double x : {106., 123., 190., 207.}) {
        p.oval(iron, x, 4, 8, 8);
        p.oval(0x9d5960, x, 5, 3, 3);
    }
    p.rect(iron, 95, 72, 87, 15, 4);
    p.poly(iron, {{53, 84}, {197, 82}, {248, 103}, {263, 190}, {234, 244}, {69, 250}, {32, 215}, {31, 130}});
    p.poly(plum, {{54, 95}, {191, 92}, {241, 109}, {256, 190}, {231, 238}, {62, 240}, {36, 212}, {36, 131}});
    p.poly(0xec3827,
           {{63, 92}, {192, 88}, {241, 109}, {255, 184}, {237, 230}, {194, 243}, {57, 235}, {38, 206}, {38, 131}});
    p.rect(0xc91f17, 43, 95, 153, 134, 12);
    p.poly(0xff6730, {{191, 94}, {242, 110}, {256, 184}, {237, 227}, {191, 240}});
    p.poly(iron, {{194, 106}, {237, 119}, {249, 181}, {196, 189}});
    p.poly(0x563f49, {{201, 111}, {234, 121}, {244, 177}, {201, 185}});
    p.poly(0xff9961, {{201, 117}, {235, 124}, {244, 150}, {201, 131}});
    p.poly(0xffcf86, {{205, 149}, {237, 134}, {238, 143}, {206, 160}});
    p.line(iron, 3, {{221, 114}, {225, 185}});
    p.rect(0x8e171c, 41, 99, 152, 102, 6);
    glass(48, 39);
    glass(93, 45);
    glass(144, 40);
    p.line(0xffd594, 4, {{40, 201}, {191, 204}, {254, 192}});
    p.line(0x721422, 1.8, {{90, 102}, {90, 235}, {141, 237}, {141, 102}});
    p.line(0xff7651, 1, {{92, 102}, {92, 234}, {143, 236}, {143, 102}});
    p.rect(0x80202b, 53, 222, 23, 4, 2);
    p.rect(0xff7f4b, 55, 223, 19, 1.3);
    p.poly(0x972231, {{59, 226}, {192, 233}, {236, 220}, {230, 235}, {187, 246}, {79, 241}});
    p.line(iron, 6, {{43, 96}, {57, 83}, {198, 82}, {248, 105}});
    p.line(0xf37f3d, 6, {{43, 100}, {192, 96}, {246, 111}});
    p.line(0xffd18a, 1.9, {{59, 89}, {194, 86}, {243, 104}});
    p.line(0xffbd70, 2.6, {{247, 114}, {258, 190}, {240, 226}});
    p.poly(0xffdda2, {{154, 221}, {163, 210}, {168, 216}, {171, 213}, {179, 222}});
    for (int i = 0; i < 5; i++)
        p.rect(iron, 204 + i * 4, 205 - i * .8, 2, 9, 1);
    p.oval(0xffdc9a, 240, 203, 4, 4);
    p.rect(iron, 71, 245, 135, 6, 3);
    return p.image();
}
void drawCabin(Surface &p, CGImageRef car, double x, double phase) {
    CGContextSaveGState(p.cg);
    CGContextTranslateCTM(p.cg, x, lineY(x));
    CGContextRotateCTM(p.cg, .016 * sin(phase * 9) + .014 * sin(phase * 18));
    CGContextScaleCTM(p.cg, .74, .74);
    p.draw(car, -232, -5);
    CGContextRestoreGState(p.cg);
}
void flock(Surface &p, double f) {
    for (int i = 0; i < 9; i++) {
        double x = 895 + i * 21 + f * 152, y = 298 - i * 5 + sin(i * 5.) * 16 - f * 52;
        double z = sin(i + f * 54) * 4, r = 4 + 2 * sin(i * 9.);
        p.line(0x462a3e, 1.3, {{x - r, y + z}, {x - 2, y - 1}, {x, y + 1}, {x + 3, y - 2}, {x + r, y + z * .82}});
    }
}
int main(int argc, char **argv) {
    auto sky = horizon(), far = ridge(0), peaks = ridge(1), car = cabin();
    CGImageRef forest[5];
    for (int k = 0; k < 5; k++)
        forest[k] = woods(k);
    Surface p(W, H);
    CGContextSetInterpolationQuality(p.cg, kCGInterpolationHigh);
    int first = argc > 1 ? atoi(argv[1]) : 0;
    for (int frame = first; frame < (argc > 1 ? first + 1 : 288); frame++) {
        double t = frame / 287.;
        p.draw(sky, 0, 0);
        p.draw(far, -7 * t, 0);
        p.draw(peaks, -24 * t, 0);
        int dx[] = {44, 90, 188, 391, 952};
        for (int k = 0; k < 4; k++)
            p.draw(forest[k], -dx[k] * t, 0);
        flock(p, t);
        for (int x = 0; x < W; x += 8) {
            double a = x, b = x + 8;
            for (double y : {0., 7.})
                p.line(0x172137, y == 0 ? 2.7 : 1.35, {{a, lineY(a) + y}, {b, lineY(b) + y}});
        }
        drawCabin(p, car, 69 + t * 1151, t);
        p.draw(forest[4], -dx[4] * t, 0);
        if (argc > 1) {
            p.png(argv[2]);
            return 0;
        }
        if (fwrite(p.bytes.data(), 1, p.bytes.size(), stdout) != p.bytes.size()) return 1;
    }
    return 0;
}
