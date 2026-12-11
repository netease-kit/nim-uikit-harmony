/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */
import { Logger } from '@nimkit/common';
import { ChatKitClient, ChatRepo, TeamMemberWithUser, TeamRepo } from '@nimkit/chatkit'
import { V2NIMMessage, V2NIMTeamMessageReadReceiptDetail, V2NIMTeamType } from '@nimsdk/base'

@ObservedV2
export class ChatReadReceiptViewModel {
  //群Id
  teamId?: string
  //消息
  message?: V2NIMMessage
  //已读回执
  @Trace readReceiptDetail: V2NIMTeamMessageReadReceiptDetail | null = null
  @Trace readMemberList: TeamMemberWithUser[] = []
  @Trace unreadMemberList: TeamMemberWithUser[] = []

  init(message?: V2NIMMessage) {
    this.message = message
    if (message) {
      this.teamId = ChatKitClient.nim.conversationIdUtil.parseConversationTargetId(message.conversationId)
    }
  }

  /**
   * 获取未读数详情
   */
  getMessageReadReceipt() {
    if (this.message) {
      ChatRepo.getTeamMessageReceiptDetail(this.message).then(
        (result) => {
          this.readReceiptDetail = result
          if (result) {
            this.getMemberList(result.readAccountList, true).catch((error: Error) => {
              Logger.error('ChatKitUI', 'net ease load read member list failed', error)
            })
          }
        }
      ).catch((error: Error) => {
        Logger.info('ChatKitUI', error.message)
      })
    }

  }

  /**
   * 获取群成员信息
   * @param accountIds
   * @param read 是否已读
   */
  async getMemberList(accountIds: string[], read: boolean) {
    if (accountIds.length <= 0) {
      return
    }
    const chunks: string[][] = [];
    //每页请求20条
    const pageSize: number = 20
    for (let i = 0; i < accountIds.length; i += pageSize) {
      chunks.push(accountIds.slice(i, i + pageSize));
    }
    if (!this.teamId) {
      return
    }
    // 分页串行 await：既避免触发频控，也保证 getMemberList 返回时列表已完整
    for (const accIds of chunks) {
      try {
        let memberList = await TeamRepo.getTeamMembersByIds(this.teamId,
          V2NIMTeamType.V2NIM_TEAM_TYPE_NORMAL, accIds)
        if (read) {
          this.readMemberList.push(...memberList)
        } else {
          this.unreadMemberList.push(...memberList)
        }
      } catch (err) {
        // 单批失败不吞成空数组：记录并上抛标准 Error，由调用方决定是否重试
        const error = err as Error
        Logger.error('ChatKitUI', 'net ease get read receipt members failed |', accIds.length, error.message)
        throw new Error(`get read receipt members failed: ${error.message}`)
      }
    }
  }
}

