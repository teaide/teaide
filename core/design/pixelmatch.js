// A port of pixelmatch's algorithm (https://github.com/mapbox/pixelmatch), used by design.diff inside the page.
//
// ISC License
//
// Copyright (c) 2019, Mapbox
//
// Permission to use, copy, modify, and/or distribute this software for any purpose
// with or without fee is hereby granted, provided that the above copyright notice
// and this permission notice appear in all copies.
//
// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
// REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND
// FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
// INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
// OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
// TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
// THIS SOFTWARE.
var pixelmatch = (function () {
  function pixelmatch(img1, img2, output, width, height, options) {
    var settings = options || {};
    var threshold = settings.threshold === undefined ? 0.1 : settings.threshold;
    var alpha = settings.alpha === undefined ? 0.1 : settings.alpha;
    var aaColor = settings.aaColor || [255, 255, 0];
    var diffColor = settings.diffColor || [255, 0, 0];
    var diffColorAlt = settings.diffColorAlt || diffColor;
    var includeAA = !!settings.includeAA;
    var diffMask = !!settings.diffMask;
    if (img1.length !== img2.length || (output && output.length !== img1.length)) throw new Error("Image sizes do not match.");
    if (img1.length !== width * height * 4) throw new Error("Image data size does not match width/height.");
    var len = width * height;
    var a32 = new Uint32Array(img1.buffer, img1.byteOffset, len);
    var b32 = new Uint32Array(img2.buffer, img2.byteOffset, len);
    var identical = true;
    for (var i = 0; i < len; i++) {
      if (a32[i] !== b32[i]) {
        identical = false;
        break;
      }
    }
    if (identical) {
      if (output && !diffMask) for (var j = 0; j < len; j++) drawGrayPixel(img1, 4 * j, alpha, output);
      return 0;
    }
    var maxDelta = 35215 * threshold * threshold;
    var diff = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        var index = y * width + x;
        var pos = index * 4;
        var delta = a32[index] === b32[index] ? 0 : colorDelta(img1, img2, pos, pos, false);
        if (Math.abs(delta) > maxDelta) {
          var aa = antialiased(img1, x, y, width, height, a32, b32) || antialiased(img2, x, y, width, height, b32, a32);
          if (!includeAA && aa) {
            if (output && !diffMask) drawPixel(output, pos, aaColor[0], aaColor[1], aaColor[2]);
          } else {
            if (output) {
              if (delta < 0) drawPixel(output, pos, diffColorAlt[0], diffColorAlt[1], diffColorAlt[2]);
              else drawPixel(output, pos, diffColor[0], diffColor[1], diffColor[2]);
            }
            diff++;
          }
        } else if (output && !diffMask) {
          drawGrayPixel(img1, pos, alpha, output);
        }
      }
    }
    return diff;
  }

  function antialiased(img, x1, y1, width, height, a32, b32) {
    var x0 = Math.max(x1 - 1, 0);
    var y0 = Math.max(y1 - 1, 0);
    var x2 = Math.min(x1 + 1, width - 1);
    var y2 = Math.min(y1 + 1, height - 1);
    var pos = y1 * width + x1;
    var zeroes = x1 === x0 || x1 === x2 || y1 === y0 || y1 === y2 ? 1 : 0;
    var min = 0;
    var max = 0;
    var minX = 0;
    var minY = 0;
    var maxX = 0;
    var maxY = 0;
    for (var x = x0; x <= x2; x++) {
      for (var y = y0; y <= y2; y++) {
        if (x === x1 && y === y1) continue;
        var delta = colorDelta(img, img, pos * 4, (y * width + x) * 4, true);
        if (delta === 0) {
          zeroes++;
          if (zeroes > 2) return false;
        } else if (delta < min) {
          min = delta;
          minX = x;
          minY = y;
        } else if (delta > max) {
          max = delta;
          maxX = x;
          maxY = y;
        }
      }
    }
    if (min === 0 || max === 0) return false;
    return (
      (hasManySiblings(a32, minX, minY, width, height) && hasManySiblings(b32, minX, minY, width, height)) ||
      (hasManySiblings(a32, maxX, maxY, width, height) && hasManySiblings(b32, maxX, maxY, width, height))
    );
  }

  function hasManySiblings(img, x1, y1, width, height) {
    var x0 = Math.max(x1 - 1, 0);
    var y0 = Math.max(y1 - 1, 0);
    var x2 = Math.min(x1 + 1, width - 1);
    var y2 = Math.min(y1 + 1, height - 1);
    var value = img[y1 * width + x1];
    var zeroes = x1 === x0 || x1 === x2 || y1 === y0 || y1 === y2 ? 1 : 0;
    for (var x = x0; x <= x2; x++) {
      for (var y = y0; y <= y2; y++) {
        if (x === x1 && y === y1) continue;
        zeroes += value === img[y * width + x] ? 1 : 0;
        if (zeroes > 2) return true;
      }
    }
    return false;
  }

  function colorDelta(img1, img2, k, m, yOnly) {
    var r1 = img1[k];
    var g1 = img1[k + 1];
    var b1 = img1[k + 2];
    var a1 = img1[k + 3];
    var r2 = img2[m];
    var g2 = img2[m + 1];
    var b2 = img2[m + 2];
    var a2 = img2[m + 3];
    if (a1 === a2 && r1 === r2 && g1 === g2 && b1 === b2) return 0;
    if (a1 < 255) {
      a1 /= 255;
      r1 = blend(r1, a1);
      g1 = blend(g1, a1);
      b1 = blend(b1, a1);
    }
    if (a2 < 255) {
      a2 /= 255;
      r2 = blend(r2, a2);
      g2 = blend(g2, a2);
      b2 = blend(b2, a2);
    }
    var lum1 = rgb2y(r1, g1, b1);
    var lum2 = rgb2y(r2, g2, b2);
    var y = lum1 - lum2;
    if (yOnly) return y;
    var i = rgb2i(r1, g1, b1) - rgb2i(r2, g2, b2);
    var q = rgb2q(r1, g1, b1) - rgb2q(r2, g2, b2);
    var delta = 0.5053 * y * y + 0.299 * i * i + 0.1957 * q * q;
    return lum1 > lum2 ? -delta : delta;
  }

  function rgb2y(r, g, b) {
    return r * 0.29889531 + g * 0.58662247 + b * 0.11448223;
  }

  function rgb2i(r, g, b) {
    return r * 0.59597799 - g * 0.2741761 - b * 0.32180189;
  }

  function rgb2q(r, g, b) {
    return r * 0.21147017 - g * 0.52261711 + b * 0.31114694;
  }

  function blend(c, a) {
    return 255 + (c - 255) * a;
  }

  function drawPixel(output, pos, r, g, b) {
    output[pos + 0] = r;
    output[pos + 1] = g;
    output[pos + 2] = b;
    output[pos + 3] = 255;
  }

  function drawGrayPixel(img, i, alpha, output) {
    var value = blend(rgb2y(img[i + 0], img[i + 1], img[i + 2]), (alpha * img[i + 3]) / 255);
    drawPixel(output, i, value, value, value);
  }

  return pixelmatch;
})();
