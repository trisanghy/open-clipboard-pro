#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <vector>

// ISO/IEC 18004 QR Code Model 2 encoder (Versions 1-15, ECC Level M, Byte mode,
// optimal mask selection 0-7). Supports URLs up to 412 bytes (both local LAN
// URLs and long Cloudflare HTTPS Quick Tunnel URLs with 64-hex bearer tokens).
namespace ocpqr {

struct Matrix {
  int size = 0;
  std::vector<uint8_t> modules;
  bool empty() const { return size <= 0 || modules.size() != size_t(size) * size_t(size); }
  void clear() { size = 0; modules.clear(); }
  bool at(int x, int y) const {
    return x >= 0 && y >= 0 && x < size && y < size && modules[size_t(y) * size_t(size) + size_t(x)] != 0;
  }
};

namespace detail {

struct VersionM {
  int version;
  int dataCodewords;
  int eccPerBlock;
  int g1Blocks;
  int g1Data;
  int g2Blocks;
  int g2Data;
};

static constexpr VersionM kVersionsM[15] = {
    {1, 16, 10, 1, 16, 0, 0},
    {2, 28, 16, 1, 28, 0, 0},
    {3, 44, 26, 1, 44, 0, 0},
    {4, 64, 18, 2, 32, 0, 0},
    {5, 86, 24, 2, 43, 0, 0},
    {6, 108, 16, 4, 27, 0, 0},
    {7, 124, 18, 4, 31, 0, 0},
    {8, 154, 22, 2, 38, 2, 39},
    {9, 182, 22, 3, 36, 2, 37},
    {10, 216, 26, 4, 43, 1, 44},
    {11, 254, 30, 1, 50, 4, 51},
    {12, 290, 22, 6, 36, 2, 37},
    {13, 334, 22, 8, 37, 1, 38},
    {14, 365, 24, 4, 40, 5, 41},
    {15, 415, 24, 5, 41, 5, 42},
};

inline std::vector<int> alignmentCoords(int version) {
  static const int table[15][4] = {
      {0, 0, 0, 0},
      {6, 18, 0, 0},
      {6, 22, 0, 0},
      {6, 26, 0, 0},
      {6, 30, 0, 0},
      {6, 34, 0, 0},
      {6, 22, 38, 0},
      {6, 24, 42, 0},
      {6, 26, 46, 0},
      {6, 28, 50, 0},
      {6, 30, 54, 0},
      {6, 32, 58, 0},
      {6, 34, 62, 0},
      {6, 26, 46, 66},
      {6, 26, 48, 70},
  };
  std::vector<int> out;
  for (int v : table[version - 1]) {
    if (v > 0) out.push_back(v);
  }
  return out;
}

inline uint8_t gfMul(uint8_t a, uint8_t b) {
  uint8_t out = 0;
  for (int i = 0; i < 8; i++) {
    if (b & 1) out ^= a;
    bool hi = (a & 0x80) != 0;
    a = uint8_t(a << 1);
    if (hi) a ^= 0x1d;
    b >>= 1;
  }
  return out;
}

inline std::vector<uint8_t> rsEcc(const uint8_t* data, size_t len, int eccCount) {
  std::vector<uint8_t> poly{1};
  uint8_t root = 1;
  for (int i = 0; i < eccCount; i++) {
    std::vector<uint8_t> next(poly.size() + 1, 0);
    for (size_t j = 0; j < poly.size(); j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], root);
    }
    poly.swap(next);
    root = gfMul(root, 2);
  }
  std::vector<uint8_t> rem(size_t(eccCount), 0);
  for (size_t k = 0; k < len; k++) {
    uint8_t factor = data[k] ^ rem[0];
    for (int i = 0; i + 1 < eccCount; i++) rem[size_t(i)] = rem[size_t(i + 1)];
    rem[size_t(eccCount - 1)] = 0;
    for (int i = 0; i < eccCount; i++) rem[size_t(i)] ^= gfMul(poly[size_t(i + 1)], factor);
  }
  return rem;
}

inline bool maskBit(int mask, int x, int y) {
  switch (mask) {
    case 0: return ((x + y) % 2) == 0;
    case 1: return (y % 2) == 0;
    case 2: return (x % 3) == 0;
    case 3: return ((x + y) % 3) == 0;
    case 4: return (((y / 2) + (x / 3)) % 2) == 0;
    case 5: return ((x * y) % 2 + (x * y) % 3) == 0;
    case 6: return ((((x * y) % 2) + ((x * y) % 3)) % 2) == 0;
    default: return ((((x + y) % 2) + ((x * y) % 3)) % 2) == 0;
  }
}

inline void writeFormat(std::vector<uint8_t>& grid, int size, int mask) {
  // ECC level M = 00
  unsigned data = unsigned(mask & 7);
  unsigned rem = data;
  for (int i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537u);
  unsigned bits = ((data << 10) | rem) ^ 0x5412u;
  auto set = [&](int x, int y, uint8_t v) { grid[size_t(y) * size_t(size) + size_t(x)] = v; };
  auto f = [&](int i) -> uint8_t { return uint8_t((bits >> i) & 1u); };
  for (int i = 0; i <= 5; i++) set(8, i, f(i));
  set(8, 7, f(6));
  set(8, 8, f(7));
  set(7, 8, f(8));
  for (int i = 9; i < 15; i++) set(14 - i, 8, f(i));
  for (int i = 0; i < 8; i++) set(size - 1 - i, 8, f(i));
  for (int i = 8; i < 15; i++) set(8, size - 15 + i, f(i));
  set(8, size - 8, 1);
}

inline int penaltyScore(const std::vector<uint8_t>& grid, int size) {
  auto at = [&](int x, int y) -> uint8_t { return grid[size_t(y) * size_t(size) + size_t(x)]; };
  int score = 0;
  // Rule 1: adjacent runs >= 5
  for (int y = 0; y < size; y++) {
    int run = 1;
    uint8_t prev = at(0, y);
    for (int x = 1; x < size; x++) {
      uint8_t cur = at(x, y);
      if (cur == prev) {
        if (++run == 5) score += 3;
        else if (run > 5) score += 1;
      } else {
        prev = cur;
        run = 1;
      }
    }
  }
  for (int x = 0; x < size; x++) {
    int run = 1;
    uint8_t prev = at(x, 0);
    for (int y = 1; y < size; y++) {
      uint8_t cur = at(x, y);
      if (cur == prev) {
        if (++run == 5) score += 3;
        else if (run > 5) score += 1;
      } else {
        prev = cur;
        run = 1;
      }
    }
  }
  // Rule 2: 2x2 blocks
  for (int y = 0; y + 1 < size; y++) {
    for (int x = 0; x + 1 < size; x++) {
      uint8_t c = at(x, y);
      if (c == at(x + 1, y) && c == at(x, y + 1) && c == at(x + 1, y + 1)) score += 3;
    }
  }
  // Rule 3: finder-like patterns
  auto matchPattern = [](const uint8_t* p) {
    static const uint8_t a[11] = {1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0};
    static const uint8_t b[11] = {0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1};
    bool ma = true, mb = true;
    for (int i = 0; i < 11; i++) {
      if (p[i] != a[i]) ma = false;
      if (p[i] != b[i]) mb = false;
    }
    return ma || mb;
  };
  std::vector<uint8_t> line(static_cast<size_t>(size), 0);
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) line[size_t(x)] = at(x, y);
    for (int x = 0; x + 11 <= size; x++)
      if (matchPattern(line.data() + x)) score += 40;
  }
  for (int x = 0; x < size; x++) {
    for (int y = 0; y < size; y++) line[size_t(y)] = at(x, y);
    for (int y = 0; y + 11 <= size; y++)
      if (matchPattern(line.data() + y)) score += 40;
  }
  // Rule 4: dark module balance
  int dark = 0;
  for (uint8_t v : grid) dark += (v != 0);
  int total = size * size;
  int k = (std::abs(dark * 20 - total * 10) + total - 1) / total;
  if (k > 0) score += (k - 1) * 10;
  return score;
}

}  // namespace detail

inline bool encode(const std::string& value, Matrix& out) {
  out.clear();
  if (value.empty()) return false;
  const detail::VersionM* spec = nullptr;
  for (const auto& v : detail::kVersionsM) {
    size_t headerBits = 4 + (v.version <= 9 ? 8 : 16);
    size_t maxBytes = (size_t(v.dataCodewords) * 8 - headerBits) / 8;
    if (value.size() <= maxBytes) {
      spec = &v;
      break;
    }
  }
  if (!spec) return false;

  const int version = spec->version;
  const int size = version * 4 + 17;
  const size_t dataBitsCap = size_t(spec->dataCodewords) * 8;

  // Build byte-mode data bitstream
  std::vector<uint8_t> bits;
  bits.reserve(dataBitsCap);
  auto putBits = [&](unsigned n, int count) {
    for (int i = count - 1; i >= 0; i--) bits.push_back(uint8_t((n >> i) & 1u));
  };
  putBits(4, 4);  // Byte mode
  putBits(unsigned(value.size()), version <= 9 ? 8 : 16);
  for (unsigned char c : value) putBits(c, 8);
  for (int i = 0; i < 4 && bits.size() < dataBitsCap; i++) bits.push_back(0);
  while (bits.size() % 8 != 0) bits.push_back(0);

  std::vector<uint8_t> dataWords;
  dataWords.reserve(size_t(spec->dataCodewords));
  for (size_t i = 0; i < bits.size(); i += 8) {
    uint8_t b = 0;
    for (int j = 0; j < 8; j++) b = uint8_t((b << 1) | bits[i + size_t(j)]);
    dataWords.push_back(b);
  }
  for (int pad = 0; dataWords.size() < size_t(spec->dataCodewords); pad++) {
    dataWords.push_back((pad % 2) ? 0x11 : 0xec);
  }

  // Split into RS blocks and interleave data + ECC codewords
  struct Block {
    std::vector<uint8_t> data;
    std::vector<uint8_t> ecc;
  };
  std::vector<Block> blocks;
  size_t pos = 0;
  for (int i = 0; i < spec->g1Blocks; i++) {
    Block blk;
    blk.data.assign(dataWords.begin() + pos, dataWords.begin() + pos + spec->g1Data);
    blk.ecc = detail::rsEcc(blk.data.data(), blk.data.size(), spec->eccPerBlock);
    blocks.push_back(std::move(blk));
    pos += size_t(spec->g1Data);
  }
  for (int i = 0; i < spec->g2Blocks; i++) {
    Block blk;
    blk.data.assign(dataWords.begin() + pos, dataWords.begin() + pos + spec->g2Data);
    blk.ecc = detail::rsEcc(blk.data.data(), blk.data.size(), spec->eccPerBlock);
    blocks.push_back(std::move(blk));
    pos += size_t(spec->g2Data);
  }

  std::vector<uint8_t> codewords;
  const int maxDataLen = std::max(spec->g1Data, spec->g2Data);
  for (int i = 0; i < maxDataLen; i++) {
    for (const auto& blk : blocks) {
      if (size_t(i) < blk.data.size()) codewords.push_back(blk.data[size_t(i)]);
    }
  }
  for (int i = 0; i < spec->eccPerBlock; i++) {
    for (const auto& blk : blocks) codewords.push_back(blk.ecc[size_t(i)]);
  }

  // Place function patterns
  std::vector<uint8_t> base(size_t(size) * size_t(size), 0);
  std::vector<uint8_t> isFunc(size_t(size) * size_t(size), 0);
  auto setFunc = [&](int x, int y, uint8_t v) {
    if (x >= 0 && x < size && y >= 0 && y < size) {
      base[size_t(y) * size_t(size) + size_t(x)] = v;
      isFunc[size_t(y) * size_t(size) + size_t(x)] = 1;
    }
  };
  auto finder = [&](int cx, int cy) {
    for (int dy = -4; dy <= 4; dy++) {
      for (int dx = -4; dx <= 4; dx++) {
        int d = std::max(std::abs(dx), std::abs(dy));
        setFunc(cx + dx, cy + dy, (d != 2 && d != 4) ? 1 : 0);
      }
    }
  };
  finder(3, 3);
  finder(size - 4, 3);
  finder(3, size - 4);

  auto coords = detail::alignmentCoords(version);
  for (size_t i = 0; i < coords.size(); i++) {
    for (size_t j = 0; j < coords.size(); j++) {
      if ((i == 0 && j == 0) || (i == 0 && j + 1 == coords.size()) || (i + 1 == coords.size() && j == 0)) continue;
      int cx = coords[i], cy = coords[j];
      for (int dy = -2; dy <= 2; dy++) {
        for (int dx = -2; dx <= 2; dx++) {
          setFunc(cx + dx, cy + dy, std::max(std::abs(dx), std::abs(dy)) != 1 ? 1 : 0);
        }
      }
    }
  }

  for (int i = 8; i < size - 8; i++) {
    setFunc(i, 6, (i % 2 == 0) ? 1 : 0);
    setFunc(6, i, (i % 2 == 0) ? 1 : 0);
  }

  // Reserve format info modules
  for (int i = 0; i <= 5; i++) setFunc(8, i, 0);
  setFunc(8, 7, 0);
  setFunc(8, 8, 0);
  setFunc(7, 8, 0);
  for (int i = 9; i < 15; i++) setFunc(14 - i, 8, 0);
  for (int i = 0; i < 8; i++) setFunc(size - 1 - i, 8, 0);
  for (int i = 8; i < 15; i++) setFunc(8, size - 15 + i, 0);
  setFunc(8, size - 8, 1);

  // Version information for v >= 7
  if (version >= 7) {
    unsigned rem = unsigned(version);
    for (int i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >> 11) * 0x1f25u);
    unsigned vbits = (unsigned(version) << 12) | rem;
    for (int i = 0; i < 18; i++) {
      uint8_t bit = uint8_t((vbits >> i) & 1u);
      int a = size - 11 + (i % 3);
      int b = i / 3;
      setFunc(b, a, bit);
      setFunc(a, b, bit);
    }
  }

  // Place data + ECC bits in standard upward/downward zigzag
  size_t bitIdx = 0;
  const size_t totalDataBits = codewords.size() * 8;
  bool up = true;
  for (int right = size - 1; right >= 1; right -= 2) {
    if (right == 6) right = 5;
    for (int j = 0; j < size; j++) {
      int y = up ? (size - 1 - j) : j;
      for (int x = right; x >= right - 1; x--) {
        size_t idx = size_t(y) * size_t(size) + size_t(x);
        if (isFunc[idx]) continue;
        uint8_t bit = 0;
        if (bitIdx < totalDataBits) {
          bit = uint8_t((codewords[bitIdx / 8] >> (7 - (bitIdx % 8))) & 1u);
          bitIdx++;
        }
        base[idx] = bit;
      }
    }
    up = !up;
  }
  if (bitIdx != totalDataBits) return false;

  // Evaluate all 8 masks and pick the lowest penalty score
  int bestScore = 0x7fffffff;
  std::vector<uint8_t> bestGrid;
  for (int mask = 0; mask < 8; mask++) {
    std::vector<uint8_t> cand = base;
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        size_t idx = size_t(y) * size_t(size) + size_t(x);
        if (!isFunc[idx] && detail::maskBit(mask, x, y)) cand[idx] ^= 1u;
      }
    }
    detail::writeFormat(cand, size, mask);
    int score = detail::penaltyScore(cand, size);
    if (score < bestScore) {
      bestScore = score;
      bestGrid.swap(cand);
    }
  }

  out.size = size;
  out.modules.swap(bestGrid);
  return true;
}

}  // namespace ocpqr
