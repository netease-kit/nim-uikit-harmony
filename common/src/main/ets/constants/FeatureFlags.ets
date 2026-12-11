/*
 * 能力开关：裁剪时按客户关闭对应能力。
 * 约定：默认全开（true），保证主版本行为不变；交付裁剪时通过 TrimConfig 关闭。
 */
export class FeatureFlags {
  /** 机器人（bot 管理 + bot 子会话） */
  static bot: boolean = true
  /** AI 用户/数字人 */
  static aiUser: boolean = true
  /** AI 助聊 AIT（@ 面板 AI、AIT 消息） */
  static ait: boolean = true
  /** AI 翻译 */
  static translate: boolean = true
  /** 搜索（全局/聊天记录/文件/图片/视频/日期） */
  static search: boolean = true
  /** 群聊（必备，恒 true） */
  static group: boolean = true
  /** 通讯录（必备，恒 true） */
  static contact: boolean = true

  /** 一次性应用裁剪配置（交付时由宿主调用） */
  static apply(config: Record<string, boolean>): void {
    FeatureFlags.bot = config.bot ?? FeatureFlags.bot
    FeatureFlags.aiUser = config.aiUser ?? FeatureFlags.aiUser
    FeatureFlags.ait = config.ait ?? FeatureFlags.ait
    FeatureFlags.translate = config.translate ?? FeatureFlags.translate
    FeatureFlags.search = config.search ?? FeatureFlags.search
    FeatureFlags.group = config.group ?? FeatureFlags.group
    FeatureFlags.contact = config.contact ?? FeatureFlags.contact
  }
}
