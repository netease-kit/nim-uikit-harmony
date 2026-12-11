/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { describe, expect, it } from '@ohos/hypium';
import { stringToUint8Array } from '../../../main/ets/utils/StringEncodeUtils';

function toHex(bytes: Uint8Array): string {
  const parts: string[] = []
  for (let i = 0; i < bytes.length; i++) {
    parts.push(bytes[i].toString(16).padStart(2, '0'))
  }
  return parts.join(',')
}

export default function stringEncodeUtilsTest() {
  describe('StringEncodeUtils_stringToUint8Array', () => {
    it('ascii_bytes_unchanged', 0, () => {
      expect(toHex(stringToUint8Array('abc123'))).assertEqual('61,62,63,31,32,33')
    })

    it('utf8_multibyte_and_emoji', 0, () => {
      // abc + 中文 + 😀 的标准 UTF-8 编码
      expect(toHex(stringToUint8Array('abc中文😀')))
        .assertEqual('61,62,63,e4,b8,ad,e6,96,87,f0,9f,98,80')
    })

    it('same_input_same_bytes', 0, () => {
      const first = toHex(stringToUint8Array('密码Passw0rd!中文'))
      const second = toHex(stringToUint8Array('密码Passw0rd!中文'))
      expect(first).assertEqual(second)
    })

    it('different_non_ascii_password_different_bytes', 0, () => {
      // 旧实现按码元截断会把这两个密码压成同一串字节
      const a = toHex(stringToUint8Array('密码A'))
      const b = toHex(stringToUint8Array('密码B'))
      expect(a === b).assertFalse()
    })
  })
}
