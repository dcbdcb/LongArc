/**
 * P6 晚间闭环页（FR-4）
 *
 * 对应 PRD 17.3 页面清单 P6：四问结构化填写 → 返回诊断 + 明日微调 → 确认生效。
 * 本步 AI 搁置，诊断与建议全部由本地规则生成（详细设计 4.2 的降级路径）。
 *
 * 四问：
 *   1. 今天哪几条战线完成了？（复选，默认带出驾驶舱已完成项）
 *   2. 卡点：选一条战线 + 选类型（或填备注让规则推断）
 *   3. 精力 1~5
 *   4. 心情 1~5
 *
 * 布局注意（吸取问题 005）：所有 width('100%') 的子项，父容器都有确定宽度。
 * 用 Toggle 而不是 Checkbox：Toggle 在各 API 版本行为一致，Checkbox 的
 * select/selectedColor 组合在部分 SDK 上有兼容问题。
 */

import { common } from '@kit.AbilityKit';
import { router, promptAction } from '@kit.ArkUI';
import { Goal, GoalType, GoalStatus } from '../model/Goal';
import { Blocker, BlockerInput, Strategy, PlanAdjustment } from '../model/Checkin';
import {
  CheckinViewModel, CheckinFormInput, CheckinResult, BlockerAdvice, emptyCheckinResult
} from '../viewmodel/CheckinViewModel';

@Entry
@Component
struct Checkin {
  private vm: CheckinViewModel = new CheckinViewModel();

  // ── 四问的 @State 镜像 ──────────────────────────────
  @State activeGoals: Goal[] = [];
  @State checkedIds: string[] = [];
  @State blockerGoalId: string = '';
  @State blockerType: Blocker = Blocker.NONE;
  @State blockerNote: string = '';
  @State energy: number = 3;
  @State mood: number = 3;
  @State note: string = '';

  // ── 结果与控制 ──────────────────────────────────────
  @State result: CheckinResult = emptyCheckinResult();
  @State showResult: boolean = false;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State tomorrow: string = '';
  @State appliedCount: number = 0;
  /** VM 的同名字段不是 @State，异步加载后必须镜像到页面状态才会重渲染 */
  @State hasCheckin: boolean = false;

  aboutToAppear(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await this.vm.load(context);
      this.activeGoals = this.vm.goals.filter((g: Goal) => g.status === GoalStatus.ACTIVE);
      this.tomorrow = this.vm.tomorrow;
      this.hasCheckin = this.vm.hasCheckin;

      // 恢复上次填的内容：今天已闭环时把记录回显出来，避免让用户重填
      const restored: CheckinFormInput | null = this.vm.restoreInput();
      if (restored !== null) {
        this.checkedIds = restored.completedGoalIds.slice();
        this.energy = restored.energy;
        this.mood = restored.mood;
        this.note = restored.note;
        if (restored.blockers.length > 0) {
          this.blockerGoalId = restored.blockers[0].goalId;
          this.blockerType = restored.blockers[0].type;
          this.blockerNote = restored.blockers[0].note;
        }
      } else {
        // 首次闭环：默认把驾驶舱已完成项勾上，少点几下
        this.checkedIds = await this.vm.loadTodayCompletedIds();
      }
      const applied: PlanAdjustment[] = await this.vm.loadApplied();
      this.appliedCount = applied.length;

      // 已闭环过：直接展示上次的建议，不重复提交
      if (this.hasCheckin) {
        const saved: CheckinResult = emptyCheckinResult();
        saved.coachText = '今天的闭环已记录，明天按下面的调整生效。';
        saved.adjustments = applied;
        saved.applied = applied.length > 0;
        this.result = saved;
        this.showResult = false;
      }
      this.errorMessage = '';
    } catch (err) {
      this.errorMessage = '加载失败，请重试';
    } finally {
      this.isLoading = false;
    }
  }

  /** 切换某条战线的完成勾选 */
  private toggleGoal(id: string, checked: boolean): void {
    if (checked) {
      if (this.checkedIds.indexOf(id) < 0) {
        this.checkedIds = this.checkedIds.concat([id]);
      }
    } else {
      this.checkedIds = this.checkedIds.filter((v: string) => v !== id);
    }
  }

  /** 组装四问输入 */
  private buildInput(): CheckinFormInput {
    const blockers: BlockerInput[] = [];
    if (this.blockerGoalId.length > 0 || this.blockerNote.trim().length > 0) {
      blockers.push({
        goalId: this.blockerGoalId,
        type: this.blockerType,
        note: this.blockerNote.trim()
      });
    }
    return {
      date: this.vm.today,
      completedGoalIds: this.checkedIds.slice(),
      blockers: blockers,
      energy: this.energy,
      mood: this.mood,
      note: this.note.trim()
    };
  }

  /** 提交：直接展示结果，不跳页（PRD 17.4） */
  private async onSubmit(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      this.result = await this.vm.submit(context, this.buildInput());
      this.hasCheckin = this.vm.hasCheckin;
      this.showResult = true;
      this.errorMessage = '';
    } catch (err) {
      this.errorMessage = '保存失败，请重试';
    }
  }

  /** 用户确认生效：写 applied 标记，并给出 Toast */
  private async onApply(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await this.vm.applyAdjustments(context, this.result.adjustments);
      this.result.applied = true;
      this.appliedCount = this.result.adjustments.length;
      promptAction.showToast({ message: '明日调整已生效', duration: 2000 });
    } catch (err) {
      this.errorMessage = '确认失败，请重试';
    }
  }

  build() {
    Column() {
      // ── 标题栏 ──────────────────────────────────────
      Row() {
        Text('今日闭环')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
        Blank()
        Button('返回')
          .fontSize(13)
          .height(32)
          .padding({ left: 14, right: 14 })
          .backgroundColor('#FFFFFF')
          .fontColor('#374151')
          .border({ width: 1, color: '#D1D5DB' })
          .onClick(() => { router.back(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 12 })

      Scroll() {
        Column({ space: 16 }) {
          if (this.isLoading) {
            Row() {
              LoadingProgress().width(24).height(24).color('#2B6CB0')
              Text('正在加载…').fontSize(13).fontColor('#6B7280').margin({ left: 8 })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 40 })
          }

          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .fontSize(12).fontColor('#D94841').width('100%').textAlign(TextAlign.Center)
          }

          // ── 第一问：今天推进了哪些 ───────────────────
          Column({ space: 10 }) {
            Text('1. 今天推进了哪几条战线？')
              .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#374151').width('100%')

            ForEach(this.activeGoals, (goal: Goal) => {
              Row() {
                Toggle({ type: ToggleType.Checkbox, isOn: this.checkedIds.indexOf(goal.goalId) >= 0 })
                  .selectedColor('#2B6CB0')
                  .onChange((checked: boolean) => { this.toggleGoal(goal.goalId, checked); })
                Text(goal.name).fontSize(14).fontColor('#1F2937').margin({ left: 10 })
                Blank()
                Text(goalTypeNameShort(goal.type))
                  .fontSize(11).fontColor('#9CA3AF')
              }
              .width('100%')
              .padding({ top: 6, bottom: 6 })
            }, (goal: Goal) => goal.goalId)
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 第二问：卡点 ─────────────────────────────
          Column({ space: 10 }) {
            Text('2. 有卡点吗？（可留空）')
              .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#374151').width('100%')

            Text('关联战线')
              .fontSize(12).fontColor('#6B7280').width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.activeGoals, (goal: Goal) => {
                Text(goal.name)
                  .fontSize(12)
                  .fontColor(this.blockerGoalId === goal.goalId ? '#FFFFFF' : '#6B7280')
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .backgroundColor(this.blockerGoalId === goal.goalId ? '#2B6CB0' : '#F3F4F6')
                  .borderRadius(14)
                  .onClick(() => { this.blockerGoalId = goal.goalId; })
              }, (goal: Goal) => goal.goalId)
            }
            .width('100%')

            Text('卡点类型（选"让系统判断"可从备注推断）')
              .fontSize(12).fontColor('#6B7280').width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.blockerOptions(), (option: BlockerOption) => {
                Text(option.label)
                  .fontSize(12)
                  .fontColor(this.blockerType === option.value ? '#FFFFFF' : '#6B7280')
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .backgroundColor(this.blockerType === option.value ? '#8B5E3C' : '#F3F4F6')
                  .borderRadius(14)
                  .onClick(() => { this.blockerType = option.value; })
              }, (option: BlockerOption) => option.value.toString())
            }
            .width('100%')

            TextInput({ text: this.blockerNote, placeholder: '例如：加班到很晚，刑法看不懂' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .onChange((value: string) => { this.blockerNote = value; })
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 第三问：精力 ─────────────────────────────
          Column({ space: 8 }) {
            Text('3. 今天精力如何？')
              .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#374151').width('100%')
            this.scorePicker(this.energy, 0)
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 第四问：心情 ─────────────────────────────
          Column({ space: 8 }) {
            Text('4. 今天心情如何？')
              .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#374151').width('100%')
            this.scorePicker(this.mood, 1)
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 备注 ─────────────────────────────────────
          TextInput({ text: this.note, placeholder: '想记下的其他事（选填）' })
            .width('100%')
            .height(40)
            .fontSize(14)
            .backgroundColor('#FFFFFF')
            .onChange((value: string) => { this.note = value; })

          if (!this.hasCheckin) {
            Button('提交闭环')
              .width('100%')
              .height(44)
              .fontSize(15)
              .backgroundColor('#2B6CB0')
              .fontColor('#FFFFFF')
              .borderRadius(10)
              .onClick(() => { this.onSubmit(); })
          }

          // ── 结果区（一屏看懂，PRD 17.1）──────────────
          if (this.showResult) {
            Column({ space: 12 }) {
              Text('教练反馈')
                .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#374151')
              Text(this.result.coachText)
                .fontSize(13).fontColor('#1F2937').lineHeight(20).width('100%')

              ForEach(this.result.advice, (item: BlockerAdvice) => {
                Column({ space: 6 }) {
                  Text(`${item.goalName} · ${item.typeLabel}`)
                    .fontSize(13).fontWeight(FontWeight.Medium).fontColor('#8B5E3C')
                  if (item.note.length > 0) {
                    Text(`卡点：${item.note}`).fontSize(12).fontColor('#6B7280')
                  }
                  ForEach(item.strategies, (s: Strategy) => {
                    Text(`· ${s.text}`).fontSize(12).fontColor('#374151').width('100%')
                  }, (s: Strategy) => s.text)
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#FAEEDA')
                .borderRadius(8)
              }, (item: BlockerAdvice) => item.goalName + item.typeLabel)

              Column({ space: 6 }) {
                Text(`明日调整（${this.tomorrow}）`)
                  .fontSize(13).fontWeight(FontWeight.Medium).fontColor('#374151')
                ForEach(this.result.adjustments, (adj: PlanAdjustment) => {
                  Text(`· ${adj.reason}（${adj.fromLevel} → ${adj.toLevel}）`)
                    .fontSize(12).fontColor('#6B7280').width('100%')
                }, (adj: PlanAdjustment) => adj.adjustmentId)
                if (this.result.adjustments.length === 0) {
                  Text('今天都推进了，明天按原计划走。')
                    .fontSize(12).fontColor('#6B7280')
                }
              }
              .width('100%')

              if (!this.result.applied && this.result.adjustments.length > 0) {
                Button('确认明日生效')
                  .width('100%')
                  .height(42)
                  .fontSize(14)
                  .backgroundColor('#2E7D5B')
                  .fontColor('#FFFFFF')
                  .borderRadius(10)
                  .onClick(() => { this.onApply(); })
              } else if (this.result.applied) {
                Text('已生效：明日驾驶舱按调整后的档位展示。')
                  .fontSize(12).fontColor('#2E7D5B').width('100%')
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#FFFFFF')
            .borderRadius(10)
          }

          if (this.appliedCount > 0 && !this.showResult) {
            Text(`明日已有 ${this.appliedCount} 条调整生效`)
              .fontSize(12).fontColor('#2E7D5B').width('100%').textAlign(TextAlign.Center)
          }

          Text('闭环记录保存在本地；明日调整需你确认后才生效，可随时回来查看。')
            .fontSize(11).fontColor('#9CA3AF').width('100%')
            .textAlign(TextAlign.Center).padding({ bottom: 24 })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F3F4F6')
  }

  /**
   * 1~5 分选择器。
   * 关键：这是 @Builder 方法，通过闭包读写父组件的 @State；
   * 不抽成独立 @Component，避免 @Prop 单向同步导致点击不回写。
   */
  @Builder
  scorePicker(current: number, kind: number) {
    Row({ space: 8 }) {
      ForEach([1, 2, 3, 4, 5], (score: number) => {
        Text(`${score}`)
          .fontSize(14)
          .fontColor(score === current ? '#FFFFFF' : '#6B7280')
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(score === current ? '#2B6CB0' : '#F3F4F6')
          .borderRadius(18)
          .onClick(() => {
            if (kind === 0) {
              this.energy = score;
            } else {
              this.mood = score;
            }
          })
      }, (score: number) => score.toString())
    }
    .width('100%')
  }

  /** 卡点选项集中定义，避免模板里重复五段 */
  private blockerOptions(): BlockerOption[] {
    return [
      { label: '让系统判断', value: Blocker.NONE },
      { label: '概念不懂', value: Blocker.CONCEPT },
      { label: '方法不会', value: Blocker.METHOD },
      { label: '动力不足', value: Blocker.MOTIVATION },
      { label: '时间不够', value: Blocker.TIME },
      { label: '身体不适', value: Blocker.BODY }
    ];
  }
}

/** 卡点按钮展示数据 */
interface BlockerOption {
  label: string;
  value: Blocker;
}

/** 战线类型短标签：页面只展示一个字，避免占宽 */
function goalTypeNameShort(type: GoalType): string {
  if (type === GoalType.DEADLINE) { return '硬截止'; }
  if (type === GoalType.DAILY_RIGID) { return '每日刚性'; }
  if (type === GoalType.PROJECT) { return '项目复利'; }
  return '记忆积累';
}
