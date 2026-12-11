/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import fs from '@ohos.file.fs';
import { BusinessError } from '@kit.BasicServicesKit';

export class FileUtils {
  // 复制文件
  // @param src 源文件路径
  // @param dest 目标文件路径
  static copyFile(src: string, dest: string) {
    if (src.length <= 0) {
      return
    }
    if (dest.length <= 0) {
      return
    }
    if (src === dest) {
      return
    }
    let file: fs.File | undefined = undefined
    try {
      file = fs.openSync(src, fs.OpenMode.READ_ONLY)
      fs.copyFileSync(file.fd, dest)
    } catch (err) {
      console.error('netease copy file failed', err);
    } finally {
      if (file !== undefined) {
        try {
          fs.closeSync(file)
        } catch (err) {
          console.error('netease close file failed', err);
        }
      }
    }
  }

  /**
   * 把 uri 指向的文件异步拷贝到缓存目录，返回目标路径。
   * 用异步 copyFile 避免在 UI 线程同步拷贝整张原图；句柄在 finally 关闭。
   */
  static async copyToCache(srcPath: string, dir: string): Promise<string> {
    const filePathSplit = srcPath.split('/')
    const dest = dir + '/' + filePathSplit[filePathSplit.length - 1]
    let file: fs.File | undefined = undefined
    try {
      file = await fs.open(srcPath, fs.OpenMode.READ_ONLY)
      await fs.copyFile(file.fd, dest)
      return dest
    } finally {
      if (file !== undefined) {
        try {
          await fs.close(file)
        } catch (err) {
          console.error('netease close file failed', err);
        }
      }
    }
  }

  // 删除目录
  // @param path 文件夹路径
  static async deleteDir(path: string) {
    if (path.length <= 0) {
      return
    }
    try {
      await fs.rmdir(path)
    } catch (err) {
      console.error('netease delete dir failed', err);
    }
  }

  // 删除文件
  // @param path 文件路径
  static async deleteFile(path: string) {
    if (path.length <= 0) {
      return
    }
    try {
      await fs.unlink(path)
    } catch (err) {
      console.error('netease delete file failed', err);
    }
  }

  static async createFile(path: string) {
    if (path.length <= 0) {
      return
    }
    let file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
    fs.createRandomAccessFile(file).then((randomAccessFile: fs.RandomAccessFile) => {
      randomAccessFile.close();
    }).catch((err: BusinessError) => {
      console.error("netease create randomAccessFile failed with error message: " + err.message + ", error code: " +
      err.code);
    }).finally(() => {
      fs.closeSync(file);
    });
  }
}
