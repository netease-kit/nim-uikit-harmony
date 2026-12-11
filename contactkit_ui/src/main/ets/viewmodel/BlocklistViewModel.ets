/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger } from '@nimkit/common';
import { ContactRepo, NEFriendUserCache, NEUserWithFriend } from '@nimkit/chatkit'
import { V2NIMFriend, V2NIMUser } from '@nimsdk/base'

@ObservedV2
export class BlocklistViewModel {
  @Trace blockList: NEUserWithFriend[] = []
  updateUserInfoFun = async (users: V2NIMUser[]) => {
    for (const user of users) {
      if (NEFriendUserCache.getInstance().isBlockAccount(user.accountId)) {
        for (let blockUser of this.blockList) {
          if (user.accountId === blockUser.user?.accountId) {
            blockUser.user = user
          }
        }
      }
    }
  }
  updateFriendInfoFun = async (friend: V2NIMFriend) => {
    for (let blockUser of this.blockList) {
      if (friend.accountId === blockUser.user?.accountId) {
        blockUser.friend = friend
        break
      }
    }
  }
  addBlockAccountFun = async (accountId: string) => {
    const userWithFriend = NEFriendUserCache.getInstance().getFriendById(accountId)
    if (userWithFriend) {
      this.blockList.push(userWithFriend)
    }
  }
  removeBlockAccountFun = async (accountId: string) => {
    for (let index = 0; index < this.blockList.length; index++) {
      if (this.blockList[index].user?.accountId === accountId) {
        this.blockList.splice(index, 1)
      }
    }
  }

  constructor() {
    ContactRepo.listener.on('updateUserInfo', this.updateUserInfoFun)
    ContactRepo.listener.on('updateFriendInfo', this.updateFriendInfoFun)
    ContactRepo.listener.on('addBlockAccount', this.addBlockAccountFun)
    ContactRepo.listener.on('removeBlockAccount', this.removeBlockAccountFun)
  }

  /**
   * 获取黑名单列表
   */
  async getBlockList() {
    try {
      const blockList = NEFriendUserCache.getInstance().getBlocklist()
      const userWithFriends = await ContactRepo.getUserWithFriendByIds(blockList)
      this.blockList = userWithFriends
    } catch (err) {
      Logger.info('ContactKit', err)
    }
  }

  /**
   * 从黑名单中移除用户
   *
   * @param accountId 用户 Id
   */
  async removeUserFromBlockList(accountId: string) {
    try {
      await ContactRepo.removeUserFromBlockList(accountId)

      // 从后往前遍历：splice 会缩短数组，缓存长度做上界会导致下标越界
      for (let index = this.blockList.length - 1; index >= 0; index--) {
        if (this.blockList[index].user?.accountId === accountId) {
          this.blockList.splice(index, 1)
        }
      }
    } catch (err) {
      Logger.info('ContactKit', err)
    }
  }

  /**
   * 添加用户到黑名单中
   *
   * @param accountId 用户 Id
   */
  async addUserToBlockList(users: NEUserWithFriend[]) {
    try {
      for (const user of users) {
        if (user.user?.accountId) {
          await ContactRepo.addUserToBlockList(user.user.accountId)
        }
      }
    } catch (err) {
      Logger.info('ContactKit', err)
    }
  }

  onDestroy() {
    ContactRepo.listener.off('updateUserInfo', this.updateUserInfoFun)
    ContactRepo.listener.off('updateFriendInfo', this.updateFriendInfoFun)
    ContactRepo.listener.off('addBlockAccount', this.addBlockAccountFun)
    ContactRepo.listener.off('removeBlockAccount', this.removeBlockAccountFun)
  }
}