/**
 * P7 新增事项页（FR-1.2 主 App「+ 新增长线」入口）
 *
 * 对应 PRD 17.3 页面清单 P7：三问输入、容量警告、降级选项，主操作「确认添加」。
 *
 * 页面职责：只做输入收集与结果展示，不写业务规则。
 * - 表单校验规则在 model/Capacity.validateForm
 * - 类型判定在 model/Capacity.inferGoalType
 * - 容量计算在 model/Capacity.checkCapacity
 * - 落库在 AddGoalViewModel.submit
 *
 * 布局注意（吸取问题 005 的教训）：
 * 凡是用到 width('100%') 的子项，其父容器必须有确定宽度。
 * 本页所有内容都在 Scroll 内的 Column 里，该 Column 显式 .width('100%')
 * 且 Scroll 本身 .width('100%')，所以百分比有确定参照，不会塌陷。
 */

import { common } from '@kit.AbilityKit';
import { router, promptAction } from '@kit.ArkUI';
import {
  Goal, GoalType, GoalStatus, goalStatusName
} from '../model/Goal';
import {
  inferGoalType, ValidationResult, CapacityResult,
  emptyValidation, emptyCapacity
} from '../model/Capacity';
import {
  AddGoalViewModel, GoalFormInput, SubmitResult
} from '../viewmodel/AddGoalViewModel';

@Entry
@Component
struct AddGoal {
  private vm: AddGoalViewModel = new AddGoalViewModel();

  // ── 表单字段：用 @State 镜像输入，onChange 更新 ──────────
  @State name: string = '';
  @State weeklyHoursText: string = '2';
  @State dailyMinutesText: string = '20';
  @State action: string = '';
  @State deadline: string = '';
  @State selectedType: GoalType = GoalType.PROJECT;
  /** 是否跳过观察期直接进驾驶舱（FR-1.6；自动转活跃要到第 8 步） */
  @State startActive: boolean = false;

  // ── 校验与容量结果 ────────────────────────────────────
  // 用默认对象初始化，避免 @State 联合类型在 ArkUI 里收窄失败。
  // showValidation / showCapacity 控制是否展示，替代 undefined 判断。
  @State validation: ValidationResult = emptyValidation();
  @State capacity: CapacityResult = emptyCapacity();
  @State showValidation: boolean = false;
  @State showCapacity: boolean = false;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State existingGoals: Goal[] = [];

  aboutToAppear(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await this.vm.load(context);
      this.existingGoals = this.vm.goals.slice();
      this.errorMessage = '';
    } catch (err) {
      this.errorMessage = '加载已有战线失败，请重试';
    } finally {
      this.isLoading = false;
    }
  }

  /**
   * 输入变化时重新算容量。
   * 校验结果只在点「确认添加」后展示，避免用户打字过程中满屏红字。
   */
  private onInputChanged(): void {
    const hours: number = Number.parseFloat(this.weeklyHoursText);
    const safeHours: number = Number.isFinite(hours) ? hours : 0;
    this.capacity = this.vm.capacity(safeHours);
    this.showCapacity = true;
  }

  /**
   * 名称或动作变化时自动推断类型（FR-1.4 自动判定）。
   * 用户手动点过类型后，autoType 置 false，不再覆盖——这就是"允许手动覆盖"。
   */
  private onTextChanged(value: string, isName: boolean): void {
    if (isName) {
      this.name = value;
    } else {
      this.action = value;
    }
    if (!this.manualType) {
      const hasDeadline: boolean = this.deadline.trim().length > 0;
      this.selectedType = inferGoalType(this.name, this.action, hasDeadline);
    }
    this.onInputChanged();
  }

  /** 用户是否手动选过类型 */
  @State manualType: boolean = false;

  /** 构造表单输入对象，提交给 VM */
  private buildInput(): GoalFormInput {
    const hours: number = Number.parseFloat(this.weeklyHoursText);
    const minutes: number = Number.parseFloat(this.dailyMinutesText);
    return {
      name: this.name,
      weeklyHours: Number.isFinite(hours) ? hours : Number.NaN,
      dailyMinutes: Number.isFinite(minutes) ? minutes : Number.NaN,
      action: this.action,
      deadline: this.deadline,
      type: this.selectedType,
      startActive: this.startActive
    };
  }

  /** 确认添加：先校验，再提交；成功后返回驾驶舱 */
  private async onSubmit(): Promise<void> {
    const input: GoalFormInput = this.buildInput();
    const result: ValidationResult = this.vm.validate(input);
    this.validation = result;
    this.showValidation = true;
    if (!result.valid) {
      this.errorMessage = '请先修正标红的输入项';
      return;
    }

    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const submitResult: SubmitResult = await this.vm.submit(context, input);
      if (submitResult.success) {
        this.errorMessage = '';
        // 用 Toast 给出成功反馈（PRD 17.6 反馈规范），再返回驾驶舱。
        // 不 await：Toast 由系统展示，返回页面后仍会浮在上层。
        promptAction.showToast({
          message: submitResult.message,
          duration: 2000
        });
        router.back();
      } else {
        this.errorMessage = submitResult.message;
      }
    } catch (err) {
      this.errorMessage = '保存失败，请重试';
    }
  }

  build() {
    Column() {
      // ── 标题栏 ──────────────────────────────────────
      Row() {
        Text('新增战线')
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
          .onClick(() => {
            router.back();
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 12 })

      Scroll() {
        Column({ space: 16 }) {
          // ── 已有战线（真机验证新增是否落库看这里）────────
          Column({ space: 8 }) {
            Text('已有战线')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')

            ForEach(this.existingGoals, (goal: Goal) => {
              Row() {
                Text(goal.name)
                  .fontSize(13)
                  .fontColor('#1F2937')
                Blank()
                Text(goalStatusName(goal.status))
                  .fontSize(11)
                  .fontColor(goal.status === GoalStatus.ACTIVE ? '#2E7D5B' : '#9CA3AF')
              }
              .width('100%')
              .padding({ top: 6, bottom: 6 })
            }, (goal: Goal) => goal.goalId)
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 三问 1：具体结果 ──────────────────────────
          Column({ space: 6 }) {
            Text('1. 具体结果（战线名称）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
            TextInput({ text: this.name, placeholder: '例如：通过法考客观题' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .onChange((value: string) => {
                this.onTextChanged(value, true);
              })
            if (this.showValidation && this.validation.nameError.length > 0) {
              Text(this.validation.nameError)
                .fontSize(11)
                .fontColor('#D94841')
            }
          }
          .width('100%')

          // ── 每日最小动作 ──────────────────────────────
          Column({ space: 6 }) {
            Text('每日最小动作')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
            TextInput({ text: this.action, placeholder: '例如：刑法真题 10 题' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .onChange((value: string) => {
                this.onTextChanged(value, false);
              })
            if (this.showValidation && this.validation.actionError.length > 0) {
              Text(this.validation.actionError)
                .fontSize(11)
                .fontColor('#D94841')
            }
          }
          .width('100%')

          // ── 三问 2：硬截止日期（选填）─────────────────
          Column({ space: 6 }) {
            Text('2. 硬截止日期（选填，格式 yyyy-MM-dd）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
            TextInput({ text: this.deadline, placeholder: '例如：2027-09-12' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .onChange((value: string) => {
                this.deadline = value;
                if (!this.manualType) {
                  this.selectedType = inferGoalType(this.name, this.action, value.trim().length > 0);
                }
              })
            if (this.showValidation && this.validation.deadlineError.length > 0) {
              Text(this.validation.deadlineError)
                .fontSize(11)
                .fontColor('#D94841')
            }
          }
          .width('100%')

          // ── 三问 3：每周可投入小时 ────────────────────
          Column({ space: 6 }) {
            Text('3. 每周可投入小时')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
            TextInput({ text: this.weeklyHoursText, placeholder: '0.5 ~ 40' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .type(InputType.Number)
              .onChange((value: string) => {
                this.weeklyHoursText = value;
                this.onInputChanged();
              })
            if (this.showValidation && this.validation.hoursError.length > 0) {
              Text(this.validation.hoursError)
                .fontSize(11)
                .fontColor('#D94841')
            }
          }
          .width('100%')

          // ── 每日保底分钟 ──────────────────────────────
          Column({ space: 6 }) {
            Text('每日保底分钟')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
            TextInput({ text: this.dailyMinutesText, placeholder: '5 ~ 240' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .backgroundColor('#FFFFFF')
              .type(InputType.Number)
              .onChange((value: string) => {
                this.dailyMinutesText = value;
              })
            if (this.showValidation && this.validation.minutesError.length > 0) {
              Text(this.validation.minutesError)
                .fontSize(11)
                .fontColor('#D94841')
            }
          }
          .width('100%')

          // ── 目标类型（自动推断 + 手动覆盖）──────────────
          Column({ space: 8 }) {
            Row() {
              Text('目标类型')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#374151')
              Blank()
              Text('自动推断，可手动修改')
                .fontSize(11)
                .fontColor('#9CA3AF')
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.typeOptions(), (option: TypeOption) => {
                Text(option.label)
                  .fontSize(12)
                  .fontColor(option.value === this.selectedType ? '#FFFFFF' : '#6B7280')
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .backgroundColor(option.value === this.selectedType ? option.color : '#F3F4F6')
                  .borderRadius(14)
                  .onClick(() => {
                    this.selectedType = option.value;
                    this.manualType = true;
                  })
              }, (option: TypeOption) => option.value)
            }
            .width('100%')
          }
          .width('100%')

          // ── 是否立即启用 ─────────────────────────────
          Column({ space: 4 }) {
            Row() {
              Column({ space: 2 }) {
                Text('立即进入驾驶舱')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#374151')
                Text('不勾选则先进 2 周观察期，只记录、不排程')
                  .fontSize(11)
                  .fontColor('#9CA3AF')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.startActive })
                .selectedColor('#2B6CB0')
                .onChange((isOn: boolean) => {
                  this.startActive = isOn;
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          // ── 容量校验结果（FR-1.5）────────────────────
          if (this.showCapacity) {
            Column({ space: 8 }) {
              Row() {
                Text('容量校验')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#374151')
                Blank()
                Text(`${this.capacity.totalHours.toFixed(1)} / ${this.capacity.budgetHours}h`)
                  .fontSize(13)
                  .fontColor(this.capacity.overloaded ? '#D94841' : '#2E7D5B')
              }
              .width('100%')

              Text(`当前 ${this.capacity.currentHours.toFixed(1)}h + 新线 ${this.capacity.newHours.toFixed(1)}h；阈值 ${this.capacity.thresholdHours.toFixed(1)}h（预算 ×1.1）`)
                .fontSize(11)
                .fontColor('#9CA3AF')
                .width('100%')

              if (this.capacity.overloaded) {
                Column({ space: 6 }) {
                  Text(`超出 ${this.capacity.overloadHours.toFixed(1)}h，建议先降级再添加`)
                    .fontSize(12)
                    .fontColor('#D94841')
                  Text('· 暂停或降级一条旧战线')
                    .fontSize(11)
                    .fontColor('#6B7280')
                  Text('· 把新线设为观察线（关掉上面的"立即进入驾驶舱"）')
                    .fontSize(11)
                    .fontColor('#6B7280')
                  Text('· 拉长目标周期，减少每周投入小时')
                    .fontSize(11)
                    .fontColor('#6B7280')
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#FEF2F2')
                .borderRadius(8)
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#FFFFFF')
            .borderRadius(10)
          }

          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .fontSize(12)
              .fontColor('#D94841')
              .width('100%')
              .textAlign(TextAlign.Center)
          }

          // ── 确认添加 ──────────────────────────────────
          Button('确认添加')
            .width('100%')
            .height(44)
            .fontSize(15)
            .backgroundColor('#2B6CB0')
            .fontColor('#FFFFFF')
            .borderRadius(10)
            .onClick(() => {
              this.onSubmit();
            })

          Text('新增战线会立刻参与排程；观察期战线只记录、不进每日驾驶舱。')
            .fontSize(11)
            .fontColor('#9CA3AF')
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ bottom: 24 })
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

  /** 类型选项：集中定义，避免页面里重复四段几乎一样的代码 */
  private typeOptions(): TypeOption[] {
    return [
      { label: '硬截止', value: GoalType.DEADLINE, color: '#D94841' },
      { label: '每日刚性', value: GoalType.DAILY_RIGID, color: '#2E7D5B' },
      { label: '项目复利', value: GoalType.PROJECT, color: '#2B6CB0' },
      { label: '记忆积累', value: GoalType.MEMORY, color: '#8B5E3C' }
    ];
  }
}

/** 类型按钮的展示数据 */
interface TypeOption {
  label: string;
  value: GoalType;
  color: string;
}
