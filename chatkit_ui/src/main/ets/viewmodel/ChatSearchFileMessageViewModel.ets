/*
 *  Copyright (c) 2022 NetEase, Inc. All rights reserved.
 *  Use of this source code is governed by a MIT license that can be
 *  found in the LICENSE file.
 */
import { Logger } from '@nimkit/common';
import { ChatKitClient, ChatRepo, collectionTypeOffset, ContactRepo, ErrorUtils, IMKitConfigCenter } from '@nimkit/chatkit'
import { ConversationSelectModel } from '@nimkit/chatkit'
import {
  V2NIMMessage,
  V2NIMMessageConfig,
  V2NIMMessageDeletedNotification,
  V2NIMMessageRevokeNotification,
  V2NIMMessageSearchExParams,
  V2NIMMessageSearchResult,
  V2NIMMessageType,
  V2NIMSendMessageParams,
  V2NIMUser
} from '@nimsdk/base'
import { clearForwardAtMark, sendMessageFailedTips } from '../common/MessageHelper'
import { buildSendMessageParams } from '../common/SendMessageParamsHelper'
import { NIMMessageInfo } from '../model/NIMMessageInfo'
import { BusinessError } from '@kit.BasicServicesKit'
import { NECommonUtils } from '@nimkit/common'

export interface ChatSearchFileMessageParams {
  conversationId: string
}

/**
 * 按月份分组的消息
 */
@ObservedV2
export class DateGroupedMessages {
  // 月份字符串，如 "10月" 或 "2024年10月"
  @Trace dateLabel: string = ''
  // 月份时间戳（当月1日0点的时间戳，用于排序）
  @Trace dateTimestamp: number = 0
  // 该日期下的消息列表
  @Trace messages: NIMMessageInfo[] = []

  constructor(dateLabel: string, dateTimestamp: number) {
    this.dateLabel = dateLabel
    this.dateTimestamp = dateTimestamp
  }

  // 生成唯一的 key，包含消息数量以确保 ForEach 能正确刷新
  getUniqueKey(): string {
    return `${this.dateLabel}_${this.messages.length}`
  }
}

const messageListLimit: number = 100

@ObservedV2
export class ChatSearchFileMessageViewModel {
  // 会话ID
  @Trace conversationId: string = ''
  // 下一次请求所需token
  @Trace pageToken: string | undefined
  // 是否正在加载
  @Trace isLoading: boolean = false
  // 是否有更多
  @Trace hasMore: boolean = true
  // 原始消息列表
  @Trace messageList: V2NIMMessage[] = []
  // 包装后的消息列表
  @Trace messageInfoList: NIMMessageInfo[] = []
  // 按日期分组的消息列表
  @Trace groupedMessageList: DateGroupedMessages[] = []
  // 已完成转换的消息数量，翻页时只转换新增部分，避免整表重建
  private convertedCount: number = 0
  // 日期分组索引，翻页时复用同一批 NIMMessageInfo 对象
  private dateGroupMap: Map<string, DateGroupedMessages> = new Map()
  // 消息删除或撤回标志
  @Trace revokeAndeDeleteMission = false
  // user map
  @Trace userMap: Map<string, V2NIMUser> = new Map()

  init(conversationId: string) {
    this.conversationId = conversationId
    // 注册消息删除监听
    ChatRepo.onDeleteMessage(this.onDeleteFun)
    // 注册消息撤回监听
    ChatRepo.onRevokeMessage(this.onRevokeFun)
  }

  // 收藏消息
  collectionMessage(msg: NIMMessageInfo,
    conversationName: string,
    senderName: string,
    avatar?: string
  ) {
    if (ErrorUtils.checkNetworkAndToast()) {
      let collectionDic: Record<string, Object> = {}
      let message = msg.message
      clearForwardAtMark(message)
      const messageString = ChatKitClient.nim.messageConverter.messageSerialization(message)
      if (messageString) {
        collectionDic['message'] = messageString
      }

      collectionDic['conversationName'] = conversationName
      collectionDic['senderName'] = senderName
      collectionDic['avatar'] = avatar ?? ''

      const collectionData = JSON.stringify(collectionDic)

      ChatRepo.addCollection({
        collectionType: message.messageType.valueOf() + collectionTypeOffset,
        collectionData: collectionData,
        uniqueId: message.messageServerId
      }).catch((err: BusinessError) => {
        ErrorUtils.handleErrorToast(err.code)
      }).finally(() => {
        NECommonUtils.showToast($r('app.string.chat_collection_success'))
      })
    }
  }

  // 查询文件消息, 可通过 pageToken 加载更多
  async searchMessages() {
    if (this.isLoading) {
      return
    }
    this.isLoading = true

    try {
      let params: V2NIMMessageSearchExParams = {
        conversationId: this.conversationId,
        messageTypes: [V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE],
        limit: messageListLimit,
        pageToken: this.pageToken,
      }
      let searchResult: V2NIMMessageSearchResult | undefined = undefined
      if (IMKitConfigCenter.enableCloudSearch) {
        searchResult = await ChatRepo.searchCloudMessagesEx(params)
      } else {
        searchResult = await ChatRepo.searchLocalMessages(params)
      }

      if (!searchResult) {
        return
      }

      const sendersSet: Set<string> = new Set()

      for (let index = searchResult.items.length - 1; index >= 0; index--) {
        let item = searchResult.items[index]
        if (item.conversationId === this.conversationId) {
          this.messageList.push(...item.messages)
          for (const msg of item.messages) {
            if (!this.userMap.has(msg.senderId))
            sendersSet.add(msg.senderId)
          }
        }
      }
      this.pageToken = searchResult.nextPageToken
      this.hasMore = searchResult.hasMore

      // preload userinfo
      try {
        const userList: V2NIMUser[] = await ContactRepo.getUserListFromCloud(Array.from(sendersSet))
        for (const u of userList) {
          this.userMap.set(u.accountId, u)
        }
      } catch (err) {
        Logger.error('ChatKitUI', 'file getUserListFromCloud error:', err)
      } finally {
        // done
      }

      // 将消息转换为 NIMMessageInfo
      this.convertToMessageInfoList()
    } catch (err) {
      Logger.error('ChatKitUI', 'ChatSearchFileMessageViewModel searchMessages error:', err)
      // throw err
    } finally {
      this.isLoading = false
    }
  }

  // 将新增的 V2NIMMessage 转换为 NIMMessageInfo 并按日期分组（只处理增量部分）
  private convertToMessageInfoList() {
    let lastMessageTime = this.messageInfoList.length > 0 ?
      this.messageInfoList[this.messageInfoList.length - 1].message.createTime : 0
    const touchedKeys: Set<string> = new Set()
    for (let i = this.convertedCount; i < this.messageList.length; i++) {
      const msg = this.messageList[i]
      const msgInfo = new NIMMessageInfo(msg)
      msgInfo.setLastMessageTime(lastMessageTime)
      lastMessageTime = msg.createTime
      this.messageInfoList.push(msgInfo)
      const dateKey: string = this.getDateKey(msg.createTime)
      let group: DateGroupedMessages | undefined = this.dateGroupMap.get(dateKey)
      if (group === undefined) {
        group = new DateGroupedMessages(this.formatDateLabel(msg.createTime), this.getDayStartTimestamp(msg.createTime))
        this.dateGroupMap.set(dateKey, group)
      }
      group.messages.push(msgInfo)
      touchedKeys.add(dateKey)
    }
    this.convertedCount = this.messageList.length
    if (touchedKeys.size === 0) {
      return
    }
    // 只重排受影响的日期分组，其余分组与列表项保持原对象，避免整表刷新
    touchedKeys.forEach((dateKey: string) => {
      const group: DateGroupedMessages | undefined = this.dateGroupMap.get(dateKey)
      if (group !== undefined) {
        group.messages = group.messages.sort((a, b) => b.message.createTime - a.message.createTime)
      }
    })
    this.groupedMessageList = Array.from(this.dateGroupMap.values())
      .sort((a, b) => b.dateTimestamp - a.dateTimestamp)
  }

  // 获取月份的唯一标识（年-月）
  private getDateKey(timestamp: number): string {
    const date = new Date(timestamp)
    return `${date.getFullYear()}-${date.getMonth() + 1}`
  }

  // 获取当月1日0点的时间戳
  private getDayStartTimestamp(timestamp: number): number {
    const date = new Date(timestamp)
    date.setDate(1)
    date.setHours(0, 0, 0, 0)
    return date.getTime()
  }

  // 格式化月份标签
  private formatDateLabel(timestamp: number): string {
    const date = new Date(timestamp)
    const now = new Date()
    const year = date.getFullYear()
    const month = date.getMonth() + 1

    // 如果是今年，不显示年份
    if (year === now.getFullYear()) {
      return `${month}月`
    } else {
      return `${year}年${month}月`
    }
  }

  // 消息发送之前调用，用于配置消息通用参数
  beforeSendMessage(params?: V2NIMSendMessageParams): V2NIMSendMessageParams | undefined {
    return buildSendMessageParams(params)
  }

  /**
   * 转发消息
   * @param msg 消息体
   * @param conversationId 转发到某个会话
   * @param params 消息参数
   * @param progress 消息发送进度
   */
  async sendForwardMessage(msg: V2NIMMessage, conversationId: string, params?: V2NIMSendMessageParams,
    progress?: (percentage: number) => void) {
    const mergedParams = this.beforeSendMessage(params)
    ChatRepo.sendMessage(msg, conversationId, mergedParams, progress).catch((err: BusinessError) => {
      Logger.error('ChatKitUI', "net ease send message error", err.code, err.message);
      sendMessageFailedTips(msg, err, conversationId)
    })
  }

  /**
   * 将多个消息转发到多个会话中，并将留言发送到多个会话中
   * @param messages 待转发的消息
   * @param conversationIds 带转发的会话
   * @param leaveText 留言
   */
  forwardMessage(messages: NIMMessageInfo[], conversationIds: ConversationSelectModel[],
    leaveText: string | undefined) {
    conversationIds.forEach((conversation) => {
      messages.forEach((message) => {
        const forwardMsg = ChatRepo.createForwardMessage(message.message)
        try {
          if (forwardMsg && conversation.conversationId) {
            this.sendForwardMessage(forwardMsg, conversation.conversationId)
          }
        } catch (err) {
          Logger.error('ChatKitUI', err)
        }
      })

      // 发送留言
      if (leaveText && leaveText.length > 0) {
        const leaveMsg = ChatRepo.createTextMessage(leaveText)
        if (leaveMsg && conversation.conversationId) {
          setTimeout(() => {
            ChatRepo.sendMessage(leaveMsg, conversation.conversationId!)
              .catch((err: BusinessError) => {
                Logger.error('ChatKitUI', "net ease send message error", err.code, err.message);
                sendMessageFailedTips(leaveMsg, err, conversation.conversationId!)
              })
          }, 200)
        }
      }
    })
  }

  // 重置搜索结果
  reset() {
    this.messageList = []
    this.messageInfoList = []
    this.groupedMessageList = []
    this.dateGroupMap.clear()
    this.convertedCount = 0
    this.pageToken = undefined
    this.hasMore = true
    this.isLoading = false
  }

  // 删除/撤回后原始列表长度变化，增量游标失效，需要整体重建一次（低频事件，可接受）
  private rebuildMessageInfoList(): void {
    this.messageInfoList = []
    this.groupedMessageList = []
    this.dateGroupMap.clear()
    this.convertedCount = 0
    this.convertToMessageInfoList()
  }

  // 删除消息回调
  private onDeleteFun = (deleteNotifications: V2NIMMessageDeletedNotification[]) => {
    for (const deleteNotification of deleteNotifications) {
      if (deleteNotification.messageRefer.conversationId === this.conversationId) {
        // 从原始消息列表中移除
        this.messageList = this.messageList.filter(
          item => item.messageClientId !== deleteNotification.messageRefer.messageClientId
        )
        // 从分组中移除
        for (const group of this.groupedMessageList) {
          group.messages = group.messages.filter(
            item => item.message.messageClientId !== deleteNotification.messageRefer.messageClientId
          )
        }
        // 移除空的分组
        this.groupedMessageList = this.groupedMessageList.filter(group => group.messages.length > 0)
      }
    }
    this.rebuildMessageInfoList()
    this.revokeAndeDeleteMission = true
  }
  // 撤回消息回调
  private onRevokeFun = (revokeNotifications: V2NIMMessageRevokeNotification[]) => {
    for (const revokeNotification of revokeNotifications) {
      if (revokeNotification.messageRefer.conversationId === this.conversationId) {
        // 从原始消息列表中移除
        this.messageList = this.messageList.filter(
          item => item.messageClientId !== revokeNotification.messageRefer.messageClientId
        )
        // 从分组中移除
        for (const group of this.groupedMessageList) {
          group.messages = group.messages.filter(
            item => item.message.messageClientId !== revokeNotification.messageRefer.messageClientId
          )
        }
        // 移除空的分组
        this.groupedMessageList = this.groupedMessageList.filter(group => group.messages.length > 0)
      }
    }
    this.rebuildMessageInfoList()
    this.revokeAndeDeleteMission = true
  }

  // 重置删除/撤回标志
  public resetRevokeAndeDeleteMission(): void {
    this.revokeAndeDeleteMission = false
  }
}
