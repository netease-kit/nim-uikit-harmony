/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { image } from '@kit.ImageKit';
import fs from '@ohos.file.fs';
import { Logger } from './Logger';

const TAG = 'ImageExifUtils';
// EXIF 的 IFD0 紧跟在 SOI 之后，读前 64KB 足够覆盖方向字段
const EXIF_HEADER_SIZE = 64 * 1024;
const TAG_ORIENTATION = 0x0112;

/**
 * 取本地图片的方向角度（顺时针，0/90/180/270）。
 * 优先用系统接口（同步 → 异步），系统接口不可用时再直接解析文件字节：
 * 部分机型/大图上 getImagePropertySync 会报 Unsupported metadata(62980124)。
 * 调用方拿到 0 时按"无需旋转"处理。
 */
export async function resolveImageRotation(imageSource: image.ImageSource, path: string): Promise<number> {
  try {
    const angle: number = orientationNameToRotation(imageSource.getImagePropertySync(image.PropertyKey.ORIENTATION));
    if (angle !== 0) {
      return angle;
    }
  } catch (err) {
    Logger.warn(TAG, 'getImagePropertySync failed, fallback to async/manual parse |', path, err);
  }

  try {
    const name: string = await imageSource.getImageProperty(image.PropertyKey.ORIENTATION);
    const angle: number = orientationNameToRotation(name);
    if (angle !== 0) {
      return angle;
    }
  } catch (err) {
    Logger.warn(TAG, 'getImageProperty failed, fallback to manual parse |', path, err);
  }

  const orientationValue: number = readJpegOrientation(path);
  const angle: number = orientationToRotation(orientationValue);
  Logger.info(TAG, 'manual exif parse |', path, orientationValue, angle);
  return angle;
}

/** 直接从文件路径取方向角度，内部负责 ImageSource 与 fd 的创建和释放 */
export async function resolveImageRotationFromFile(path: string): Promise<number> {
  let imageSource: image.ImageSource | undefined = undefined;
  let file: fs.File | undefined = undefined;
  try {
    file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    imageSource = image.createImageSource(file.fd);
    return await resolveImageRotation(imageSource, path);
  } catch (err) {
    Logger.warn(TAG, 'resolveImageRotationFromFile failed, manual parse only |', path, err);
    return orientationToRotation(readJpegOrientation(path));
  } finally {
    imageSource?.release();
    if (file !== undefined) {
      fs.closeSync(file);
    }
  }
}

/**
 * 直接从本地 JPEG 字节里解析 EXIF 方向（1~8）。
 * 解析不出来时返回 0，调用方按"无需旋转"处理。
 */
export function readJpegOrientation(path: string): number {
  let file: fs.File | undefined = undefined;
  try {
    const size: number = fs.statSync(path).size;
    if (size <= 0) {
      return 0;
    }
    const readSize: number = Math.min(size, EXIF_HEADER_SIZE);
    const buffer = new ArrayBuffer(readSize);
    file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    const readLen: number = fs.readSync(file.fd, buffer, { offset: 0, length: readSize });
    return parseJpegOrientation(buffer.slice(0, readLen));
  } catch (err) {
    Logger.warn(TAG, 'readJpegOrientation failed', path, err);
    return 0;
  } finally {
    if (file !== undefined) {
      fs.closeSync(file);
    }
  }
}

/** 解析 JPEG 的 APP1(Exif) 段，返回 Orientation 原始值（1~8），失败返回 0 */
export function parseJpegOrientation(buffer: ArrayBuffer): number {
  if (buffer.byteLength < 4) {
    return 0;
  }
  const view = new DataView(buffer);
  if (view.getUint16(0, false) !== 0xFFD8) {
    return 0; // 不是 JPEG
  }
  let offset = 2;
  while (offset + 4 <= view.byteLength) {
    if (view.getUint8(offset) !== 0xFF) {
      offset++;
      continue;
    }
    const marker = view.getUint8(offset + 1);
    if (marker === 0xDA) {
      return 0; // 进入压缩数据，后面不会再有 EXIF
    }
    const segmentLength = view.getUint16(offset + 2, false);
    if (segmentLength < 2) {
      return 0;
    }
    if (marker === 0xE1) {
      const segmentStart = offset + 4;
      const isExif = segmentStart + 6 <= view.byteLength && view.getUint8(segmentStart) === 0x45 &&
        view.getUint8(segmentStart + 1) === 0x78 && view.getUint8(segmentStart + 2) === 0x69 &&
        view.getUint8(segmentStart + 3) === 0x66;
      if (isExif) {
        return readOrientationFromTiff(view, segmentStart + 6);
      }
    }
    offset += 2 + segmentLength;
  }
  return 0;
}

/** 在 TIFF 头（IFD0）里找 Orientation 标签 */
function readOrientationFromTiff(view: DataView, tiffStart: number): number {
  if (tiffStart + 8 > view.byteLength) {
    return 0;
  }
  const littleEndian: boolean = view.getUint16(tiffStart, false) === 0x4949;
  const ifdOffset: number = view.getUint32(tiffStart + 4, littleEndian);
  const ifdStart: number = tiffStart + ifdOffset;
  if (ifdStart + 2 > view.byteLength) {
    return 0;
  }
  const entryCount: number = view.getUint16(ifdStart, littleEndian);
  for (let index = 0; index < entryCount; index++) {
    const entryStart: number = ifdStart + 2 + index * 12;
    if (entryStart + 12 > view.byteLength) {
      return 0;
    }
    if (view.getUint16(entryStart, littleEndian) === TAG_ORIENTATION) {
      return view.getUint16(entryStart + 8, littleEndian);
    }
  }
  return 0;
}

/** 系统返回的方向名（如 right-top / left-bottom）转顺时针角度 */
export function orientationNameToRotation(orientationName: string): number {
  switch ((orientationName ?? '').trim().toLowerCase()) {
    case 'right-top':
    case 'left-top':
      return 90;
    case 'bottom-right':
      return 180;
    case 'left-bottom':
    case 'right-bottom':
      return 270;
    default:
      return 0;
  }
}

/** EXIF 方向值（1~8）转顺时针角度；镜像类（2/4/5/7）按不旋转处理 */
export function orientationToRotation(orientationValue: number): number {
  switch (orientationValue) {
    case 6: // right-top
      return 90;
    case 3: // bottom-right
      return 180;
    case 8: // left-bottom
      return 270;
    default:
      return 0;
  }
}
