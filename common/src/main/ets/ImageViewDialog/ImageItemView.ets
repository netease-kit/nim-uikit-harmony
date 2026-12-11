/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { image } from '@kit.ImageKit';
import { matrix4, window } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import fs from '@ohos.file.fs';
import { OffsetModel } from './model/OffsetModel';
import { ScaleModel } from './model/ScaleModel';
import { runWithAnimation } from '../utils/FuncUtils';
import { WindowSizeManager } from '../utils/WindowSizeManagers';
import { Logger } from '../utils/Logger';
import { resolveImageRotation } from '../utils/ImageExifUtils';


/*
  图片查看器 item
 */
@ComponentV2
export struct ImageItemView {
  @Local isEnableOffset: boolean = false;
  @Local imageScaleInfo: ScaleModel = new ScaleModel(1.0, 1.0, 1.5, 0.3);
  @Local imageOffsetInfo: OffsetModel = new OffsetModel(0, 0);
  @Local matrix: matrix4.Matrix4Transit = matrix4.identity().copy();
  @Local imagePixelMap: image.PixelMap | null = null; // 当前图片pixelMap，用于Image组件显示
  @Local fitWH: "width" | "height" | undefined = "width"; // 表示当前图片是根据宽度适配还是高度适配
  @Local imageDefaultSize: image.Size = { width: 0, height: 0 }; // 图片默认大小，即，与屏幕大小最适配的显示大小
  @Local isImageLoaded: boolean = false; // 图片是否已加载完成
  @Local rotatedPixelMap: image.PixelMap | undefined = undefined; // 已按 EXIF 转正的图片
  @Local rotationPending: boolean = false; // 正在转正：先显示占位，避免先横后竖
  @Local showLoadingProgress: boolean = false; // 下载/解码超过一小段时间才显示进度，避免闪一下
  // 占位图：优先用消息缓存的缩略图，没有就本地原图快速解一张小图，转正完成前只展示它
  @Local placeholderPixelMap: image.PixelMap | undefined = undefined;
  // 当前正在展示的地址：换成本地原图时先保持不变，等新图解码完成再切，避免闪空
  @Local displayedUri: string = '';
  @Local loadFailed: boolean = false;
  @Param imageUri: string = ""; // 当前图片uri
  @Param thumbPixelMap?: image.PixelMap = undefined; // 缓存的缩略图 PixelMap（用于图片加载前显示占位图）
  @Param thumbUri: string = ""; // 消息自身的缩略图地址：原图解码/下载期间铺在底层
  @Param isActive: boolean = false; // 是否是当前正在看的这一页
  @Param isNearActive: boolean = false; // 是否在左右邻页（需要提前解码，滑过去直接出原图）
  imageWHRatio: number = 0; // 图片原始宽高比
  imageW: number = 0; // 图片原始宽
  imageH: number = 0; // 图片原始高
  windowSizeManager: WindowSizeManager = new WindowSizeManager(getContext(this));
  private loadingProgressTimer: number = -1;

  /**
   * 根据图片宽高比及窗口大小计算图片的默认宽高，即，图片最适配屏幕的大小
   * @param imageWHRatio：图片原始宽高比
   * @param size：窗口大小{with:number,height:number}
   * @returns image.Size
   */
  calcImageDefaultSize(imageWHRatio: number, size: window.Size): image.Size {
    let width = 0
    let height = 0;
    if (imageWHRatio > size.width / size.height) {
      // 图片宽高比大于屏幕宽高比，图片默认以屏幕宽度进行显示
      width = size.width;
      height = size.width / imageWHRatio;
    } else {
      height = size.height;
      width = size.height * imageWHRatio;
    }
    return { width: width, height: height };
  }

  /**
   * 根据图片大小（宽高<=屏幕宽高）和屏幕大小计算图片放大适配屏幕进行显示的缩放倍率
   * @param imageSize：图片当前大小
   * @param windowSize：窗口大小
   * @returns：缩放倍率
   */
  calcFitScaleRatio(imageSize: image.Size, windowSize: window.Size): number {
    let ratio: number = 1.0;
    if (windowSize.width > imageSize.width) {
      ratio = windowSize.width / imageSize.width;
    } else {
      ratio = windowSize.height / imageSize.height;
    }
    return ratio;
  }

  /**
   * 在图片消失时，将当前图片的信息设置为默认值
   */
  resetCurrentImageInfo(): void {
    this.imageScaleInfo.reset();
    this.imageOffsetInfo.reset();
    this.matrix = matrix4.identity().copy();
  }

  /**
   * 在偏移时评估是否到达边界，以便进行位移限制与图片的切换
   * @returns：长度为4的boolean数组，表示上下左右是否到达边界
   */
  evaluateBound(): boolean[] {
    return [false, false, false, false];
  }

  aboutToAppear(): void {
    this.displayedUri = this.imageUri
    if (!this.isActive && !this.isNearActive) {
      return
    }
    this.preparePlaceholder()
    this.rotateByExif()
    this.scheduleLoadingProgress()
  }

  // 滑动切到这一页时再解码/转正
  @Monitor('isActive')
  onActiveChanged(): void {
    if (!this.isActive) {
      return
    }
    this.preparePlaceholder()
    this.rotateByExif()
    this.scheduleLoadingProgress()
  }

  // 邻页提前解码原图：滑过去时 rotatedPixelMap 已就绪，直接出原图
  @Monitor('isNearActive')
  onNearActiveChanged(): void {
    if (!this.isNearActive || this.isActive) {
      return
    }
    this.preparePlaceholder()
    this.rotateByExif()
  }

  aboutToDisappear(): void {
    this.clearLoadingProgressTimer()
  }

  /**
   * 预览地址会被后台下载替换（缩略图 URL → 本地原图），换地址后要重新解码转正并重新等加载。
   */
  @Monitor('imageUri')
  onImageUriChanged(): void {
    // 关键：不先清掉当前画面（rotatedPixelMap / isImageLoaded），
    // 等新地址解码完成后再一次性替换，否则会闪一下黑/白
    this.rotationPending = false
    this.loadFailed = false
    this.clearLoadingProgressTimer()
    this.displayedUri = this.imageUri
    this.isImageLoaded = false
    this.preparePlaceholder()
    this.scheduleLoadingProgress()
    this.rotateByExif()
  }

  @Monitor('thumbPixelMap')
  onThumbPixelMapChanged(): void {
    if (this.thumbPixelMap !== undefined) {
      this.placeholderPixelMap = this.thumbPixelMap
    }
  }

  /**
   * 转正完成前只展示占位缩略图：优先用消息缓存（秒出），没有则把本地原图按小尺寸解一张，
   * 保证不会露出未转正的画面，也不会黑屏。
   */
  private preparePlaceholder(): void {
    // 已下载的图直接用原图，不再铺垫缩略图
    if (this.imageUri.startsWith('file://')) {
      this.placeholderPixelMap = undefined
      return
    }
    if (this.thumbPixelMap !== undefined) {
      this.placeholderPixelMap = this.thumbPixelMap
    }
  }

  private scheduleLoadingProgress(): void {
    this.clearLoadingProgressTimer()
    // 本地图/已缓存图通常瞬间加载完成，延迟 150ms 再出进度，避免正常打开时闪一下
    this.loadingProgressTimer = setTimeout(() => {
      this.loadingProgressTimer = -1
      this.showLoadingProgress = this.shouldShowLoadingProgress()
    }, 150)
  }

  /**
   * 还在用远程缩略图占位（原图未下载完成）时也要转圈，
   * 只有地址已经是本地 file:// 且已经解码完成才不显示。
   */
  /**
   * 缩略图占位层：只在"原图还没出来"且"主图不是缩略图本身"时显示，
   * 原图就绪后立刻撤掉，避免出现前面原图后面还垫一张的叠加。
   */
  private shouldShowThumbLayer(): boolean {
    // 已下载/已就绪的图：直接原图，绝不铺垫缩略图
    if (this.rotatedPixelMap !== undefined || this.displayedUri.startsWith('file://')) {
      return false
    }
    if (this.displayedUri.length > 0 && this.displayedUri === this.thumbUri) {
      return false
    }
    return this.placeholderPixelMap !== undefined || this.thumbUri.length > 0
  }

  private shouldShowLoadingProgress(): boolean {
    if (this.loadFailed) {
      return false
    }
    // 已下载：直接出原图，不转圈
    if (this.displayedUri.startsWith('file://')) {
      return false
    }
    // 还没下载：缩略图 + 圆圈，直到原图替换进来
    return true
  }

  private clearLoadingProgressTimer(): void {
    if (this.loadingProgressTimer >= 0) {
      clearTimeout(this.loadingProgressTimer)
      this.loadingProgressTimer = -1
    }
  }

  /**
   * 预览解码不会应用图片的 EXIF 旋转：先解码、把像素转正，再按转正后的尺寸参与布局，
   * 既不会歪也不会被裁。转正期间先显示占位，避免"先横后竖"的闪屏。
   */
  private async rotateByExif(): Promise<void> {
    if (!this.isActive && !this.isNearActive) {
      return
    }
    if (!this.imageUri.startsWith('file://')) {
      return
    }
    // GIF 没有 EXIF 方向，也不需要逐帧解码转正：直接按原图播放动画
    if (this.imageUri.toLowerCase().endsWith('.gif')) {
      this.rotationPending = false
      this.placeholderPixelMap = undefined
      this.rotatedPixelMap = undefined
      this.displayedUri = this.imageUri
      this.isImageLoaded = false
      return
    }
    this.rotationPending = true
    let imageSource: image.ImageSource | undefined = undefined
    let file: fs.File | undefined = undefined
    let path: string = ''
    try {
      path = new fileUri.FileUri(this.imageUri).path
      file = fs.openSync(path, fs.OpenMode.READ_ONLY)
      imageSource = image.createImageSource(file.fd)
      const angle: number = await resolveImageRotation(imageSource, path)
      const pixelMap: image.PixelMap | undefined = await imageSource.createPixelMap()
      if (!pixelMap) {
        Logger.warn('ImageViewer', 'createPixelMap returned empty, keep original orientation |', path)
        this.rotationPending = false
        this.placeholderPixelMap = undefined
        this.displayedUri = this.imageUri
        this.isImageLoaded = false
        return
      }
      if (angle !== 0) {
        await pixelMap.rotate(angle)
      }
      const info: image.ImageInfo = await pixelMap.getImageInfo()
      this.imageWHRatio = info.size.width / info.size.height
      this.imageDefaultSize = this.calcImageDefaultSize(this.imageWHRatio, this.windowSizeManager.size)
      this.fitWH = this.imageDefaultSize.width === this.windowSizeManager.size.width ? "width" : "height"
      this.rotatedPixelMap = pixelMap
      this.rotationPending = false
      this.placeholderPixelMap = undefined
      this.displayedUri = this.imageUri
    } catch (err) {
      // 转正失败不能让预览崩掉，但要留下证据，避免再次出现"静默不转正"
      Logger.warn('ImageViewer', 'rotateByExif failed, keep original orientation |', path, err)
      this.rotationPending = false
      this.placeholderPixelMap = undefined
      this.rotatedPixelMap = undefined
      this.displayedUri = this.imageUri
      this.isImageLoaded = false
    } finally {
      imageSource?.release()
      if (file !== undefined) {
        fs.closeSync(file)
      }
    }
  }

  build() {
    Stack() {
      // 占位层：原图还没解码好时先铺缩略图，转圈时后面不会是黑的
      if (this.shouldShowThumbLayer()) {
        if (this.placeholderPixelMap !== undefined) {
          Image(this.placeholderPixelMap)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
        } else if (this.thumbUri.length > 0) {
          Image(this.thumbUri)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
        }
      }


      // 原图还在下载/解码时给一个圆形进度，避免"点开黑屏干等"
      if (this.showLoadingProgress && this.shouldShowLoadingProgress()) {
        LoadingProgress()
          .width(48)
          .height(48)
          .color('#FFFFFF')
      }

      if (this.rotatedPixelMap !== undefined) {
        Image(this.rotatedPixelMap)
          .width(this.fitWH === "width" ? '100%' : undefined)
          .height(this.fitWH === "height" ? '100%' : undefined)
          .aspectRatio(this.imageWHRatio)
          .objectFit(ImageFit.Cover)
          .autoResize(false)
          .transform(this.matrix)
          .offset({ x: this.imageOffsetInfo.currentX, y: this.imageOffsetInfo.currentY })
      } else {
      Image(this.displayedUri)// 宽高只根据其尺寸设置一个，通过保持宽高比来设置另一个属性
        .width(this.fitWH === "width" ? '100%' : undefined)
        .height(this.fitWH === "height" ? '100%' : undefined)
        .aspectRatio(this.imageWHRatio)
        .objectFit(ImageFit.Cover)// 保持宽高比进行缩放，可以超出父组件，以便实现多图切换的增强功能
        .autoResize(false)
        .transform(this.matrix)// 通过matrix控制图片的缩放
        .defaultFocus(true)
        .offset({
          // 通过offset控制图片的偏移
          x: this.imageOffsetInfo.currentX,
          y: this.imageOffsetInfo.currentY
        })
        .onComplete(data => {
          if (data) {
            this.isImageLoaded = true // 图片加载完成
            this.showLoadingProgress = false
            this.loadFailed = false
            this.placeholderPixelMap = undefined
            this.imageW = px2vp(data.componentWidth)
            this.imageH = px2vp(data.componentHeight)
            this.imageWHRatio = data.width / data.height;
            this.imageDefaultSize = this.calcImageDefaultSize(this.imageWHRatio, this.windowSizeManager.size);
            if (this.imageDefaultSize.width === this.windowSizeManager.size.width) {
              this.fitWH = "width";
            } else {
              this.fitWH = "height";
            }
            this.imageScaleInfo.maxScaleValue += this.fitWH === "width" ?
              (this.windowSizeManager.size.height / this.imageDefaultSize.height) :
              (this.windowSizeManager.size.width / this.imageDefaultSize.width);
          }
        })
        .onError(() => {
          // 图片加载失败时，如果有缓存的 PixelMap，则保持显示占位图
          this.showLoadingProgress = false
          this.loadFailed = true
          console.debug('netease ImageItemView onError, imageUri:', this.imageUri)
        })
      }
    }
    .onBlur(() => {
      this.resetCurrentImageInfo();
    })
    .backgroundColor(Color.Black)
    .alignContent(Alignment.Center)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .width('100%')
    .height('100%')
    .gesture(
      GestureGroup(
        GestureMode.Exclusive,
        // 双击切换图片大小
        TapGesture({ count: 2 })
          .onAction(() => {
            let fn: Function;
            // 已经是放大状态下，双击缩小
            if (this.imageScaleInfo.scaleValue > this.imageScaleInfo.defaultScaleValue) {
              fn = () => {
                this.imageScaleInfo.reset();
                this.imageOffsetInfo.reset();
                this.matrix = matrix4.identity().copy();
              };
            } else {
              // 已经是缩小状态，双击放大
              fn = () => {
                const ratio: number = this.calcFitScaleRatio(this.imageDefaultSize, this.windowSizeManager.size);
                this.imageScaleInfo.scaleValue = ratio;
                this.imageOffsetInfo.reset();
                this.matrix = matrix4.identity().scale({
                  x: ratio,
                  y: ratio,
                }).copy();
                this.imageScaleInfo.stash();
              }
            }
            runWithAnimation(fn);
          }),
        // 双指捏合缩放图片
        PinchGesture({ fingers: 2, distance: 1 })
          .onActionUpdate((event: GestureEvent) => {
            this.imageScaleInfo.scaleValue = this.imageScaleInfo.lastValue * event.scale;
            // 缩放时不允许大于最大缩放因子+额外缩放因子，不允许小于默认大小-额外缩放因子，额外缩放因子用于提升用户体验
            if (this.imageScaleInfo.scaleValue > this.imageScaleInfo.maxScaleValue *
              (1 + this.imageScaleInfo.extraScaleValue)
            ) {
              this.imageScaleInfo.scaleValue = this.imageScaleInfo.maxScaleValue *
                (1 + this.imageScaleInfo.extraScaleValue);
            }
            if (this.imageScaleInfo.scaleValue < this.imageScaleInfo.defaultScaleValue *
              (1 - this.imageScaleInfo.extraScaleValue)) {
              this.imageScaleInfo.scaleValue = this.imageScaleInfo.defaultScaleValue *
                (1 - this.imageScaleInfo.extraScaleValue);
            }
            // matrix默认缩放中心为组件中心
            this.matrix = matrix4.identity().scale({
              x: this.imageScaleInfo.scaleValue,
              y: this.imageScaleInfo.scaleValue,
            }).copy();
            console.debug(this.imageScaleInfo.toString());
          })
          .onActionEnd((event: GestureEvent) => {
            /**
             * 当小于默认大小时，恢复为默认大小
             */
            if (this.imageScaleInfo.scaleValue < this.imageScaleInfo.defaultScaleValue) {
              runWithAnimation(() => {
                this.imageScaleInfo.reset();
                this.imageOffsetInfo.reset();
                this.matrix = matrix4.identity().copy();
              })
            }
            // 当大于最大缩放因子时，恢复到最大
            if (this.imageScaleInfo.scaleValue > this.imageScaleInfo.maxScaleValue) {
              runWithAnimation(() => {
                this.imageScaleInfo.scaleValue = this.imageScaleInfo.maxScaleValue;
                this.matrix = matrix4.identity()
                  .scale({
                    x: this.imageScaleInfo.maxScaleValue,
                    y: this.imageScaleInfo.maxScaleValue
                  });
              })
            }
            this.imageScaleInfo.stash();
          }),
        // 滑动图片
        PanGesture({ fingers: 1 })// 默认大小下左右滑动应当是切换图片
          .tag('pan_darg')
          .onActionUpdate((event: GestureEvent) => {
            this.imageOffsetInfo.currentX = this.imageOffsetInfo.lastX + event.offsetX;
            this.imageOffsetInfo.currentY = this.imageOffsetInfo.lastY + event.offsetY;
          })
          .onActionEnd((event: GestureEvent) => {
            const maxX = (this.imageScaleInfo.scaleValue * this.imageW - this.windowSizeManager.size.width) / 2.0
            const maxY = (this.imageScaleInfo.scaleValue * this.imageH - this.windowSizeManager.size.height) / 2.0 +
            this.windowSizeManager.topRectHeight + this.windowSizeManager.bottomRectHeight
            if (Math.abs(this.imageOffsetInfo.currentX) > maxX || Math.abs(this.imageOffsetInfo.currentY) > maxY) {
              runWithAnimation(() => {
                if (maxX > 0 && Math.abs(this.imageOffsetInfo.currentX) > maxX) {
                  if (this.imageOffsetInfo.currentX < 0) {
                    this.imageOffsetInfo.currentX = Math.max(this.imageOffsetInfo.currentX, -maxX)
                  } else {
                    this.imageOffsetInfo.currentX = Math.min(this.imageOffsetInfo.currentX, maxX)
                  }
                }

                if (maxY > 0 && Math.abs(this.imageOffsetInfo.currentY) > maxY) {
                  if (this.imageOffsetInfo.currentY < 0) {
                    this.imageOffsetInfo.currentY = Math.max(this.imageOffsetInfo.currentY, -maxY)
                  } else {
                    this.imageOffsetInfo.currentY = Math.min(this.imageOffsetInfo.currentY, maxY)
                  }
                }
              })
            }

            this.imageOffsetInfo.stash();
          })
      ),
    )
    .onGestureJudgeBegin((gestureInfo: GestureInfo, event: BaseGestureEvent) => {
      if (gestureInfo.tag === 'pan_darg') {
        if (this.imageScaleInfo.scaleValue === this.imageScaleInfo.defaultScaleValue) {
          // 默认大小下不允许移动
          return GestureJudgeResult.REJECT
        }
      }
      return GestureJudgeResult.CONTINUE;
    })
  }
}