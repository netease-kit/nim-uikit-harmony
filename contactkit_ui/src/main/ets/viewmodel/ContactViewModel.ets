/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger } from '@nimkit/common';
import { ContactRepo, NEAIUserCache, NEFriendUserCache, NEUserWithFriend, TeamRepo } from '@nimkit/chatkit'
import { GetUnreadCountStr, initalLetter } from '@nimkit/common'
import { V2NIMAIUser, V2NIMFriend, V2NIMUser } from '@nimsdk/base'
import { NEContactSection, NEContactSectionDataSource, SelectUserWithFriend } from '../model/NEContactSection'
import { systemDateTime } from '@kit.BasicServicesKit'

const digitRegular = /[0-9]/
const azRegular = /[A-Z]/

class ContactSortEntry {
  friend: NEUserWithFriend
  name: string

  constructor(friend: NEUserWithFriend, name: string) {
    this.friend = friend
    this.name = name
  }
}

@ObservedV2
export class ContactViewModel {
  @Trace friendList: NEUserWithFriend[] = []
  @Trace aiUserList: NEUserWithFriend[] = []
  @Trace friendSection: NEContactSectionDataSource = new NEContactSectionDataSource()
  @Trace initalList: string[] = []

  updateUserInfoFun = async (users: V2NIMUser[]) => {
    await Promise.all(
      users.map(async (user) => {
        if (NEFriendUserCache.getInstance().isFriend(user.accountId)) {
          const oldUser = this.findContactModel(user.accountId)
          if (oldUser &&
            (oldUser?.user?.name !== user.name || oldUser?.user?.avatar !== user.avatar)) {
            this.removeFromContact(user.accountId)
          }
          const userWithFriend = NEFriendUserCache.getInstance().getFriendById(user.accountId)
          if (userWithFriend) {
            await this.addToContact(userWithFriend)
          }
        }
      })
    )
  }

  updateFriendInfoFun = async (friend: V2NIMFriend) => {
    const oldUser = this.findContactModel(friend.accountId)
    // if (oldUser && oldUser.friend?.alias !== friend.alias) {
    if (oldUser) { // 回调来之前，old 数据已经是最新了。没办法判断变更，导致少了一次 remove
      this.removeFromContact(friend.accountId)
    }

    const user = NEFriendUserCache.getInstance().getFriendById(friend.accountId)
    const isFriend = NEFriendUserCache.getInstance().isFriend(friend.accountId)

    if (user && isFriend) {
      this.addToContact(user)
    }
  }

  removeFriendInfoFun = async (accountId: string) => {
    this.removeFromContact(accountId)
  }

  addBlockAccountFun = async (accountId: string) => {
    this.removeFromContact(accountId)
  }

  removeBlockAccountFun = async (accountId: string) => {
    const user = NEFriendUserCache.getInstance().getFriendById(accountId)
    if (user) {
      this.addToContact(user)
    }
  }

  constructor() {
    ContactRepo.listener.on('updateUserInfo', this.updateUserInfoFun)
    ContactRepo.listener.on('updateFriendInfo', this.updateFriendInfoFun)
    ContactRepo.listener.on('removeFriendInfo', this.removeFriendInfoFun)
    ContactRepo.listener.on('addBlockAccount', this.addBlockAccountFun)
    ContactRepo.listener.on('removeBlockAccount', this.removeBlockAccountFun)
  }

  async getAIUserList(filterList: string[] = []): Promise<NEUserWithFriend[]> {
    try {
      await NEAIUserCache.getInstance().load()
      const aiUsers: V2NIMAIUser[] = NEAIUserCache.getAIUserList()
      this.aiUserList = aiUsers
        .filter((aiUser: V2NIMAIUser) => {
          return !!aiUser.accountId && !filterList.includes(aiUser.accountId)
        })
        .map((aiUser: V2NIMAIUser) => {
          return new NEUserWithFriend({
            user: aiUser
          })
        })
      return this.aiUserList
    } catch (err) {
      Logger.error('ContactKit', err)
    }
    return []
  }

  // 获取好友列表
  async getFriendList(filterList: string[] = []): Promise<NEContactSection[] | undefined> {
    try {
      const friendUserCache = NEFriendUserCache.getInstance()
      if (friendUserCache.isEmpty() || !friendUserCache.hasLoadedFriendList()) {
        await ContactRepo.getBlockList()
        await ContactRepo.getFriendList()
      }
      return this.applyFriendList(filterList)
    } catch (err) {
      Logger.error('ContactKit', err)
    }
    return undefined
  }

  /**
   * 登录同步完成后再拉一次好友列表：首屏可能在好友全量同步下发前就拉到空列表，
   * 而 SDK 全量好友同步不抛事件，不重新拉取会一直显示空列表。
   */
  async refreshFriendList(filterList: string[] = []): Promise<NEContactSection[] | undefined> {
    try {
      await ContactRepo.getBlockList()
      await ContactRepo.getFriendList()
      return this.applyFriendList(filterList)
    } catch (err) {
      Logger.error('ContactKit', err)
    }
    return undefined
  }

  private applyFriendList(filterList: string[]): NEContactSection[] | undefined {
    const friendList: NEUserWithFriend[] = NEFriendUserCache.getInstance().getFriendListNotInBlocklist()
    if (friendList) {
      this.friendList = friendList
      const contactList = this.formatFriends(friendList, filterList)
      this.friendSection.replaceList(contactList)
      return contactList
    }
    return undefined
  }

  // 格式化好友列表（按分组排序）
  formatFriends(friendList: NEUserWithFriend[], filterList: string[]): NEContactSection[] {
    let contactList: NEContactSection[] = []
    let initalDict: Map<string, ContactSortEntry[]> = new Map<string, ContactSortEntry[]>()
    let digitList: ContactSortEntry[] = []
    let specialCharList: ContactSortEntry[] = []

    // 每个好友只取一次展示名：分组用它、排序也用它，避免重复 showName()
    friendList.forEach((friend: NEUserWithFriend) => {
      const accountId = friend.user?.accountId
      if (!accountId || filterList.includes(accountId)) {
        return
      }
      const name = friend.showName()
      if (!name) {
        return
      }
      let inital = ContactRepo.pinyinHasMap.get(name)
      if (!inital) {
        inital = initalLetter(name)
        ContactRepo.pinyinHasMap.set(name, inital)
      }
      const entry = new ContactSortEntry(friend, name)
      if (digitRegular.test(inital)) {
        digitList.push(entry)
      } else if (!azRegular.test(inital)) {
        specialCharList.push(entry)
      } else {
        const bucket = initalDict.get(inital)
        if (bucket) {
          bucket.push(entry)
        } else {
          initalDict.set(inital, [entry])
        }
      }
    })

    // 按已算好的展示名排序，最后才包成 SelectUserWithFriend
    const sortAndWrap = (entries: ContactSortEntry[]): SelectUserWithFriend[] => {
      if (entries.length > 1) {
        entries.sort((a: ContactSortEntry, b: ContactSortEntry): number => {
          if (a.name < b.name) {
            return -1
          }
          if (a.name > b.name) {
            return 1
          }
          return 0
        })
      }
      return entries.map((entry: ContactSortEntry) => new SelectUserWithFriend(entry.friend))
    }

    const digitFriends = sortAndWrap(digitList)
    const specialCharFriends = sortAndWrap(specialCharList)
    for (const key of initalDict.keys()) {
      const value = initalDict.get(key)
      if (value) {
        contactList.push(new NEContactSection(key, sortAndWrap(value)))
      }
    }

    const initalSortFunc = (s1: NEContactSection, s2: NEContactSection) => {
      if (s1.initial < s2.initial) {
        return -1
      }
      if (s1.initial > s2.initial) {
        return 1
      }
      return 0
    }

    contactList.sort(initalSortFunc)
    const specialList = digitFriends.concat(specialCharFriends)
    if (specialList.length > 0) {
      contactList.push(new NEContactSection("#", specialList))
    }

    // 获取侧边字母导航栏
    this.initalList = contactList.map((value, index, arr) => {
      return value.initial
    })

    return contactList
  }

  // 添加好友到通讯录
  async addToContact(userWithFriend: NEUserWithFriend): Promise<void> {
    let name = userWithFriend.showName()
    let user = new SelectUserWithFriend(userWithFriend)
    if (name) {
      let inital = initalLetter(name)
      if (digitRegular.test(inital)) {
        inital = '#'
      } else if (!azRegular.test(inital)) {
        inital = '#'
      }

      for (let title = 0; title < this.friendSection.contactSections.length; title++) {
        let contactSection = this.friendSection.contactSections[title]
        // 当前分组已存在
        if (contactSection.initial === inital) {
          // 判断是否已经存在
          for (const friend of contactSection.contacts.contacts) {
            if (friend.user?.accountId === userWithFriend.user?.accountId) {
              return
            }
          }

          // 已有分组中插入
          for (let index = 0; index < contactSection.contacts.contacts.length; index++) {
            if (name < contactSection.contacts.contacts[index].showName()) {
              contactSection.contacts.addData(index, user)
              return
            }
          }
          // 尾插
          contactSection.contacts.push(user)
          return
        }
      }

      // 无当前分组
      let contactSection = new NEContactSection(inital, [userWithFriend])
      if (inital !== '#') {
        for (let index = 0; index < this.friendSection.contactSections.length; index++) {
          // 保证字母分组在【#】之前
          if (this.friendSection.contactSections[index].initial === '#') {
            this.friendSection.addData(index, contactSection)
            return
          }
          if (inital < this.friendSection.contactSections[index].initial) {
            this.friendSection.addData(index, contactSection)
            return
          }
        }
      }
      // 尾插
      this.friendSection.push(contactSection)
    }
  }

  // 从通讯录中移除好友
  removeFromContact(accountId: string) {
    for (let title = 0; title < this.friendSection.contactSections.length; title++) {
      const contactSection = this.friendSection.contactSections[title]
      contactSection.contacts.delete(accountId)
      if (contactSection.contacts.contacts.length <= 0) {
        this.friendSection.delete(contactSection.initial)
      }
    }
  }

  // 查询好友并返回
  findContactModel(accountId: string): SelectUserWithFriend | undefined {
    if (NEFriendUserCache.getInstance().isFriend(accountId)) {
      for (const section of this.friendSection.contactSections) {
        let model = section?.contacts.contacts.find(contact => contact.user?.accountId === accountId)
        if (model) {
          return model
        }
      }
    }
    return undefined
  }

  // 获取好友申请未读数
  async getUnreadApplication() {
    try {
      const count = await ContactRepo.getAddApplicationUnreadCount()
      if (count > 0) {
        return GetUnreadCountStr(count)
      }
      return undefined
    } catch (err) {
      Logger.info('ContactKit', err)
      return undefined
    }
  }

  // 获取入群验证消息未读数
  async getUnreadTeamVerify() {
    try {
      const count = await TeamRepo.getTeamJoinActionInfoUnreadCount()
      if (count && count > 0) {
        return GetUnreadCountStr(count)
      }
      return undefined
    } catch (err) {
      Logger.info('ContactKit', err)
      return undefined
    }
  }

  onDestroy() {
    ContactRepo.listener.off('updateUserInfo', this.updateUserInfoFun)
    ContactRepo.listener.off('updateFriendInfo', this.updateFriendInfoFun)
    ContactRepo.listener.off('removeFriendInfo', this.removeFriendInfoFun)
    ContactRepo.listener.off('addBlockAccount', this.addBlockAccountFun)
    ContactRepo.listener.off('removeBlockAccount', this.removeBlockAccountFun)
  }
}
