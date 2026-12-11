/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger } from '@nimkit/common';
import { taskpool } from '@kit.ArkTS';
import { LogLevel, NIMEStrAnyObj, V2NIMErrorImpl } from '@nimsdk/base';

import fs from '@ohos.file.fs';

@Concurrent
async function writeLogger(filePath: string, level: string, label: string, message: string,
  ...args: NIMEStrAnyObj[]) {
  //  CELLULAR = 0, WIFI = 1, ETHERNET = 3, VPN = 4
  // date formatter
  const date = new Date()
  const milliseconds: number = date.getMilliseconds()
  const formattedMilliseconds: string = ("00" + milliseconds).slice(-3);
  const dateStr = `${date.getMonth() +
    1}-${date.getDate()} ${date.getHours()}:${date.getMinutes()}:${date.getSeconds()}:${formattedMilliseconds}`
  const prefix = `[${dateStr}]: ${level}: ${label}: ${message} `
  // args formatter
  let tempStr = args.map((item) => {
    if (item instanceof V2NIMErrorImpl) {
      let desc = `${item.name}\n code: ${item.code}\n message: "${item.message}"\n detail: ${item.detail ?
      JSON.stringify(item.detail) : ''}`
      if (item?.detail?.rawError) {
        desc += `\n rawError: ${item.detail.rawError.message}`
      }
      return desc
    } else if (item instanceof Error) {
      return item && item.message ? item.message : item
    } else if (typeof item === 'object') {
      return JSON.stringify(item).replace(/^\[|\]$/g, "").replace(/^\[|\]$/g, "")
    } else {
      return item
    }
  }).join(' ')

  tempStr = tempStr.replace(/^"|"$/g, '')

  const logMessage = tempStr ? `${prefix + ': ' + tempStr}\n` : `${prefix}\n`

  const file: fs.File = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.APPEND)
  try {
    fs.writeSync(file.fd, logMessage)
  } finally {
    // 写失败（磁盘满/权限变化）也必须关闭，否则每行日志泄漏一个 fd
    fs.closeSync(file)
  }
}

export class LoggerKitImpl {
  // 本地日志，默认保存 15 天
  private static readonly LoggerFileEffectivePeriod: number = 15
  logDir: string = ''
  sequenceRunner: taskpool.SequenceRunner
  logLevel: LogLevel
  isOpenConsoleLog: boolean
  private currentLogPath: string

  public constructor(cacheDir: string, logLevel?: LogLevel, isOpenConsoleLog?: boolean) {
    this.logDir = cacheDir + '/nim_kit_log'
    this.checkLoggerEffectivePeriod(this.logDir)
    const formattedDate = this.formattedDate()
    this.currentLogPath = this.logDir + `/nim_kit_${formattedDate}.txt`
    this.sequenceRunner = new taskpool.SequenceRunner()
    this.logLevel = logLevel ?? LogLevel.Debug
    this.isOpenConsoleLog = isOpenConsoleLog ?? true
  }

  async write(level: LogLevel, label: string, message: string, ...args: NIMEStrAnyObj[]): Promise<void> {
    this.consoleLog(level, label, message, args)
    const filePath = this.currentLogPath
    const task = new taskpool.Task(writeLogger, filePath, level, label, message, args)
    this.sequenceRunner.execute(task)
  }

  consoleLog(level: LogLevel, label: string, message: string, args: NIMEStrAnyObj[]) {
    // console log
    message = message.slice(0, 2000)
    if (!this.isOpenConsoleLog) {
      return
    }
    // 无附加参数时 args[0] 不存在，直接解引用会抛 TypeError（诊断路径自身抛错）
    let extra = ''
    if (args.length > 0 && args[0] !== undefined && args[0] !== null) {
      extra = JSON.stringify(args[0])
    }
    if (level === LogLevel.Debug) {
      Logger.debug('ChatKit', label, message, extra)
    } else if (level === LogLevel.Info) {
      Logger.info('ChatKit', label, message, extra)
    } else if (level === LogLevel.Error) {
      Logger.error('ChatKit', label, message, extra)
    } else if (level === LogLevel.Warn) {
      Logger.warn('ChatKit', label, message, extra)
    }
  }

  public getLogDirectory(): string {
    return this.logDir
  }

  public getLogFilePath(): string {
    return this.currentLogPath
  }

  async checkLoggerEffectivePeriod(fileDir: string): Promise<void> {
    try {
      // 获取log list
      // 目录不存在时 accessSync 会抛错，原写法直接落 catch，导致 mkdir 与 15 天淘汰都不执行
      let dirExists = true
      try {
        dirExists = fs.accessSync(this.logDir)
      } catch (accessErr) {
        dirExists = false
      }
      if (!dirExists) {
        fs.mkdirSync(this.logDir, true);
      }

      let fileList: Array<string> = await fs.listFile(fileDir, { recursion: false, listNum: 0 })
      //  大于等于 15 时，淘汰最久的
      if (fileList.length >= LoggerKitImpl.LoggerFileEffectivePeriod) {
        fileList.sort((a, b) => a.localeCompare(b))
        let oldestName: string = fileList[0]
        let oldestFilePath = `${fileDir}/${oldestName}`
        await fs.unlink(oldestFilePath)
      }
    } catch (e) {
      // 不能用 this.write 记录：它内部还会走 consoleLog，可能再次抛错，导致淘汰失败分支自身崩掉
      Logger.error('ChatKit', 'checkLoggerEffectivePeriod', `fail:${JSON.stringify(e)}, filename ${fileDir}`)
    }
  }

  private formattedDate(): string {
    const date = new Date()
    const formattedDate = Intl.DateTimeFormat("en-US",
      { year: "numeric", month: "numeric", day: "numeric" }
    ).format(date)
      .replace(/\//g, '_');
    return formattedDate
  }
}