/**
 * Native low-latency H.264/HEVC sink backed by OH_VideoDecoder.
 * mime: 1 = H.264 (video/avc), 2 = HEVC (video/hevc).
 */
export const probe: () => string;

export const create: (surfaceId: string, mime: number, width: number, height: number) => boolean;

/** data may be an ArrayBuffer or a Uint8Array; offset/length are bytes. */
export const pushFrame: (data: Uint8Array | ArrayBuffer, offset: number, length: number, isKey: boolean) => number;

export const release: () => void;

export const stats: () => string;
