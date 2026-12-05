import { buffer } from '@kit.ArkTS';

/**
 * Small binary helpers shared by the Osmium wire implementation.
 * Everything is little endian unless stated otherwise; the protocol is
 * explicitly little endian on x86 hosts.
 */
export class Bytes {
  static ascii(text: string): Uint8Array {
    const out = new Uint8Array(text.length);
    for (let i = 0; i < text.length; i++) {
      out[i] = text.charCodeAt(i) & 0x7f;
    }
    return out;
  }

  static utf8(text: string): Uint8Array {
    const buf = buffer.from(text, 'utf-8');
    const out = new Uint8Array(buf.length);
    for (let i = 0; i < buf.length; i++) {
      out[i] = buf[i];
    }
    return out;
  }

  static utf8Text(data: Uint8Array): string {
    const copy = new Uint8Array(data.length);
    for (let i = 0; i < data.length; i++) {
      copy[i] = data[i];
    }
    return buffer.from(copy.buffer).toString('utf-8');
  }

  private static toBuffer(data: Uint8Array): Uint8Array {
    const copy = new Uint8Array(data.length);
    for (let i = 0; i < data.length; i++) {
      copy[i] = data[i];
    }
    return copy;
  }

  static base64(data: Uint8Array): string {
    return buffer.from(Bytes.toBuffer(data).buffer).toString('base64');
  }

  static base64Url(data: Uint8Array): string {
    const standard = Bytes.base64(data);
    return standard.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  private static base64Value(ch: string): number {
    const c = ch.charCodeAt(0);
    if (c >= 65 && c <= 90) {
      return c - 65;
    }
    if (c >= 97 && c <= 122) {
      return c - 97 + 26;
    }
    if (c >= 48 && c <= 57) {
      return c - 48 + 52;
    }
    if (ch === '+') {
      return 62;
    }
    if (ch === '/') {
      return 63;
    }
    return -1;
  }

  /**
   * Decodes standard or URL-safe base64. The decoder is written by hand so the
   * result never depends on the platform buffer implementation (HarmonyOS has
   * disagreed with Node on padded/unpadded input before). Whitespace and PEM
   * armour are ignored; anything else that is not base64 throws.
   */
  static fromBase64(text: string): Uint8Array {
    let clean = text.trim();
    if (clean.indexOf('-----BEGIN') >= 0) {
      clean = clean.replace(/-----[^-]*-----/g, '');
    }
    let body = '';
    for (let i = 0; i < clean.length; i++) {
      const ch = clean.charAt(i);
      if (ch === ' ' || ch === '\r' || ch === '\n' || ch === '\t') {
        continue;
      }
      if (ch === '=') {
        continue;
      }
      if (ch === '-') {
        body += '+';
      } else if (ch === '_') {
        body += '/';
      } else {
        body += ch;
      }
    }
    const mod = body.length % 4;
    if (mod === 1) {
      throw new Error('base64 长度无效');
    }
    const out = new Uint8Array(Math.floor(body.length * 3 / 4));
    let outPos = 0;
    let i = 0;
    while (i < body.length) {
      const remain = body.length - i;
      const c0 = Bytes.base64Value(body.charAt(i));
      const c1 = remain > 1 ? Bytes.base64Value(body.charAt(i + 1)) : 0;
      const c2 = remain > 2 ? Bytes.base64Value(body.charAt(i + 2)) : 0;
      const c3 = remain > 3 ? Bytes.base64Value(body.charAt(i + 3)) : 0;
      if (c0 < 0 || c1 < 0 || (remain > 2 && c2 < 0) || (remain > 3 && c3 < 0)) {
        throw new Error('base64 字符无效');
      }
      const triple = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
      out[outPos++] = (triple >> 16) & 0xff;
      if (remain > 2) {
        out[outPos++] = (triple >> 8) & 0xff;
      }
      if (remain > 3) {
        out[outPos++] = triple & 0xff;
      }
      i += 4;
    }
    return out.subarray(0, outPos);
  }

  /**
   * Accepts a base64 decoded P-256 host key. Hosts normally send the 91 byte
   * X.509 SubjectPublicKeyInfo, but older builds emitted the raw 65 byte
   * uncompressed point; wrap the latter so cryptoFramework can import it.
   */
  static normalizeP256PublicKey(data: Uint8Array): Uint8Array {
    if (data.length === 65 && data[0] === 0x04) {
      const prefix = new Uint8Array([
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86,
        0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a,
        0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
        0x42, 0x00
      ]);
      return Bytes.concat([prefix, data]);
    }
    return data;
  }

  static fromBase64Url(text: string): Uint8Array {
    return Bytes.fromBase64(text);
  }

  static hex(data: Uint8Array, upper: boolean): string {
    const chars = upper ? '0123456789ABCDEF' : '0123456789abcdef';
    let out = '';
    for (let i = 0; i < data.length; i++) {
      const v = data[i];
      out += chars.charAt((v >> 4) & 0x0f);
      out += chars.charAt(v & 0x0f);
    }
    return out;
  }

  static fromHex(text: string): Uint8Array {
    const clean = text.trim();
    const out = new Uint8Array(Math.floor(clean.length / 2));
    for (let i = 0; i < out.length; i++) {
      const hi = parseInt(clean.substring(i * 2, i * 2 + 1), 16);
      const lo = parseInt(clean.substring(i * 2 + 1, i * 2 + 2), 16);
      out[i] = ((hi << 4) | lo) & 0xff;
    }
    return out;
  }

  static concat(parts: Uint8Array[]): Uint8Array {
    let total = 0;
    for (let i = 0; i < parts.length; i++) {
      total += parts[i].length;
    }
    const out = new Uint8Array(total);
    let offset = 0;
    for (let i = 0; i < parts.length; i++) {
      out.set(parts[i], offset);
      offset += parts[i].length;
    }
    return out;
  }

  static slice(data: Uint8Array, start: number, end: number): Uint8Array {
    const from = start < 0 ? Math.max(0, data.length + start) : Math.min(start, data.length);
    const to = end < 0 ? Math.max(0, data.length + end) : Math.min(end, data.length);
    if (to <= from) {
      return new Uint8Array(0);
    }
    const out = new Uint8Array(to - from);
    out.set(data.subarray(from, to));
    return out;
  }

  static xorCopy(data: Uint8Array, index: number, value: number): Uint8Array {
    const out = new Uint8Array(data.length);
    out.set(data);
    if (index >= 0 && index < out.length) {
      out[index] = (out[index] ^ value) & 0xff;
    }
    return out;
  }

  static equal(a: Uint8Array, b: Uint8Array): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) {
        return false;
      }
    }
    return true;
  }

  static u16le(value: number): Uint8Array {
    const out = new Uint8Array(2);
    out[0] = value & 0xff;
    out[1] = (value >> 8) & 0xff;
    return out;
  }

  static u32le(value: number): Uint8Array {
    const out = new Uint8Array(4);
    out[0] = value & 0xff;
    out[1] = (value >> 8) & 0xff;
    out[2] = (value >> 16) & 0xff;
    out[3] = (value >>> 24) & 0xff;
    return out;
  }

  static u64le(value: number): Uint8Array {
    const out = new Uint8Array(8);
    let rest = value;
    for (let i = 0; i < 8; i++) {
      out[i] = rest % 256;
      rest = Math.floor(rest / 256);
    }
    return out;
  }

  static i32le(value: number): Uint8Array {
    return Bytes.u32le(value < 0 ? value + 0x100000000 : value);
  }

  static f32le(value: number): Uint8Array {
    const out = new Uint8Array(4);
    const view = new DataView(out.buffer);
    view.setFloat32(0, value, true);
    return out;
  }

  static readU16le(data: Uint8Array, offset: number): number {
    return (data[offset] & 0xff) | ((data[offset + 1] & 0xff) << 8);
  }

  static readU32le(data: Uint8Array, offset: number): number {
    const b0 = data[offset] & 0xff;
    const b1 = data[offset + 1] & 0xff;
    const b2 = data[offset + 2] & 0xff;
    const b3 = data[offset + 3] & 0xff;
    return b0 + b1 * 0x100 + b2 * 0x10000 + b3 * 0x1000000;
  }

  static readI32le(data: Uint8Array, offset: number): number {
    const u = Bytes.readU32le(data, offset);
    return u > 0x7fffffff ? u - 0x100000000 : u;
  }

  static readU64le(data: Uint8Array, offset: number): number {
    const lo = Bytes.readU32le(data, offset);
    const hi = Bytes.readU32le(data, offset + 4);
    return hi * 0x100000000 + lo;
  }

  static readF32le(data: Uint8Array, offset: number): number {
    const view = new DataView(data.buffer, data.byteOffset, data.length);
    return view.getFloat32(offset, true);
  }

  static readCString(data: Uint8Array, offset: number, length: number): string {
    let end = offset;
    const limit = Math.min(data.length, offset + length);
    while (end < limit && data[end] !== 0) {
      end++;
    }
    return Bytes.utf8Text(data.subarray(offset, end));
  }
}
