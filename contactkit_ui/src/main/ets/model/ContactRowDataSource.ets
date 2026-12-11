/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { NEUserWithFriend } from '@nimkit/chatkit'

/** 通讯录列表的一行：字母头 或 好友行 */
@ObservedV2
export class ContactFlatRow {
  isHeader: boolean = false
  initial: string = ''
  friend: NEUserWithFriend | undefined = undefined

  constructor(isHeader: boolean, initial: string, friend?: NEUserWithFriend) {
    this.isHeader = isHeader
    this.initial = initial
    this.friend = friend
  }
}

/** 首屏物化的行数，之后每次滚动到底再追加一批 */
export const CONTACT_ROW_CHUNK: number = 80

/**
 * 通讯录扁平行数据源：全量行只做分组映射，列表按块物化，
 * 避免一次把上万条好友都建成 ListItem。
 */
@ObservedV2
export class ContactRowDataSource implements IDataSource {
  private allRows: ContactFlatRow[] = []
  private loadedRows: ContactFlatRow[] = []
  private listeners: DataChangeListener[] = []

  totalCount(): number {
    return this.loadedRows.length
  }

  getData(index: number): ContactFlatRow {
    return this.loadedRows[index]
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener)
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index = this.listeners.indexOf(listener)
    if (index >= 0) {
      this.listeners.splice(index, 1)
    }
  }

  /** 重建全量数据：首屏只物化第一批 */
  reset(rows: ContactFlatRow[]): void {
    this.allRows = rows
    const firstChunk = rows.slice(0, CONTACT_ROW_CHUNK)
    this.loadedRows = []
    this.notifyReloaded()
    if (firstChunk.length > 0) {
      this.appendRows(firstChunk)
    }
  }

  /** 已物化的行数 */
  loadedCount(): number {
    return this.loadedRows.length
  }

  /** 全量行数 */
  totalRows(): number {
    return this.allRows.length
  }

  /** 全部行（只读用途，如字母定位） */
  rows(): ContactFlatRow[] {
    return this.allRows
  }

  /** 还有未物化的行 */
  hasMore(): boolean {
    return this.loadedRows.length < this.allRows.length
  }

  /** 追加下一批 */
  loadMore(): void {
    if (!this.hasMore()) {
      return
    }
    const next = this.allRows.slice(this.loadedRows.length, this.loadedRows.length + CONTACT_ROW_CHUNK)
    this.appendRows(next)
  }

  /** 确保指定下标之前的行都已物化（字母索引跳转用） */
  ensureLoadedTo(index: number): void {
    const target = Math.min(index + 1, this.allRows.length)
    if (target <= this.loadedRows.length) {
      return
    }
    const next = this.allRows.slice(this.loadedRows.length, target)
    this.appendRows(next)
  }

  private appendRows(rows: ContactFlatRow[]): void {
    if (rows.length <= 0) {
      return
    }
    const start = this.loadedRows.length
    for (let i = 0; i < rows.length; i++) {
      this.loadedRows.push(rows[i])
    }
    this.listeners.forEach((listener: DataChangeListener) => {
      for (let i = 0; i < rows.length; i++) {
        listener.onDataAdd(start + i)
      }
    })
  }

  private notifyReloaded(): void {
    this.listeners.forEach((listener: DataChangeListener) => {
      listener.onDataReloaded()
    })
  }
}
