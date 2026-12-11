/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { util } from '@kit.ArkTS';

/**
 * 将字符串按 UTF-8 编码为字节数组。
 *
 * 不能按 charCodeAt 逐位取低 8 位：UTF-16 码元收窄会让不同密码算出相同字节，
 * 进而得到同一个 MD5 token。
 */
export function stringToUint8Array(str: string): Uint8Array {
  return new util.TextEncoder().encodeInto(str)
}
