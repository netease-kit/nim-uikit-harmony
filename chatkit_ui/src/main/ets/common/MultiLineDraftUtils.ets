/**
 * 换行消息「收起」后，草稿在单行富文本编辑器里的形态是「标题\n正文」。
 *
 * 判定依据是收起时记录下来的标题，而不是「文本里有没有换行」：
 * 手工输入/粘贴得到的多行文本没有收起记录，仍然按普通文本处理（翻译整段、发送文本消息）。
 *
 * 注意：单行模式下发送的普通文本消息里 `\n` 原样保留，这是历史行为，不在本工具类处理范围内。
 */
import { AitMessage } from '@nimkit/chatkit'
import { AitManager } from '../manager/ait/AitManager'

export interface CollapsedMultiLineDraft {
  // 收起时记录的标题；只有它是当前文本前缀时才算换行消息草稿
  title: string
  // 当前文本里标题之后的全部内容
  body: string
  // 当前输入是否仍为收起后的换行消息草稿
  isDraft: boolean
}

export function resolveCollapsedMultiLineDraft(text: string, collapsedTitle: string): CollapsedMultiLineDraft {
  if (collapsedTitle.length === 0) {
    return { title: '', body: text, isDraft: false }
  }
  const prefix = `${collapsedTitle}\n`
  if (!text.startsWith(prefix)) {
    // 标题被改动或换行被删掉，不再视为换行消息草稿
    return { title: '', body: text, isDraft: false }
  }
  return { title: collapsedTitle, body: text.substring(prefix.length), isDraft: true }
}

export function joinCollapsedMultiLineDraft(title: string, body: string): string {
  return `${title}\n${body}`
}

/**
 * 收起后的草稿在单行编辑器里是「标题\n正文」，@ 的坐标按这整段文本计算（含标题与换行）。
 * 发送换行消息时正文是独立字段，必须把坐标平移到正文内，否则正文与扩展对不上，两端都识别不到这个 @。
 */
export function rebaseCollapsedAitToBody(aitManager: AitManager | undefined, title: string): void {
  if (aitManager === undefined) {
    return
  }
  const model = aitManager.getAitModel()
  if (model === undefined || model.aitBlocks.size === 0) {
    return
  }
  const prefixLength: number = title.length > 0 ? title.length + 1 : 0
  if (prefixLength === 0) {
    return
  }
  const blocks: Array<[string, AitMessage]> = []
  model.aitBlocks.forEach((block: AitMessage, account: string) => {
    blocks.push([account, block])
  })
  aitManager.cleanAit()
  blocks.forEach((item: [string, AitMessage]) => {
    const account: string = item[0]
    const block: AitMessage = item[1]
    block.segments.forEach((segment) => {
      const start: number = segment.start - prefixLength
      if (start >= 0) {
        aitManager.addAitWithText(account, block.text, start)
      }
    })
  })
}
