/**
 * 容量校验与类型判定（领域规则层）
 *
 * 对应 PRD：
 * - FR-1.3 AI 三问（具体结果 / 硬截止日期 / 每周可投入小时）
 * - FR-1.4 目标类型判定（自动判定且允许手动覆盖）
 * - FR-1.5 容量校验（新线折算周小时数，与现有线求和，超载给降级建议）
 * - 8.3 容量校验规则（周占用 > 周预算 × 1.1 触发降级建议）
 *
 * 为什么单独建这个文件：
 * 这是「业务规则」，不该写进页面或 VM。纯函数 + 零 @kit 依赖带来两个好处：
 * 1. 可以在 Node 环境下单测（不依赖数据库和 UI）
 * 2. 页面只负责收集输入、展示结果，规则改了不影响界面代码
 *
 * 本步的简化（见配套学习文档「与详细设计的差异」）：
 * - PRD 公式是 Σ(每日最小动作时长 × 每周频次) + 复习时长；
 *   这里用 Goal.weeklyBudgetHours（三问里用户申报的"每周可投入小时"）直接求和，
 *   语义一致且更好教学，后续接入排程引擎时再按频次精算。
 * - 周预算是常量 32h；P8 设置页做完后改为从偏好设置读取。
 */

import { Goal, GoalType, GoalStatus } from './Goal';

/**
 * 用户每周总预算（小时）。
 * 四条种子线合计 29h，给 32h 留一点余量——这样添加一条新线时
 * 大概率触发超载提示，方便真机验证降级建议的展示。
 * 未来接入 P8「我的与设置」后，这里改为读用户设定值。
 */
export const DEFAULT_WEEKLY_BUDGET_HOURS: number = 32;

/** 超载系数：PRD 8.3 规定周占用 > 预算 × 1.1 才触发降级 */
export const OVERLOAD_FACTOR: number = 1.1;

/** 表单校验结果：每项独立，便于页面逐条提示 */
export interface ValidationResult {
  valid: boolean;
  nameError: string;
  hoursError: string;
  minutesError: string;
  actionError: string;
  deadlineError: string;
}

/** 容量校验结果：页面直接绑定展示 */
export interface CapacityResult {
  currentHours: number;      // 现有活跃线的周投入合计
  newHours: number;          // 新线申报的周投入
  totalHours: number;        // 合计
  budgetHours: number;       // 周预算
  thresholdHours: number;    // 超载阈值 = 预算 × 1.1
  overloaded: boolean;       // 是否超载
  overloadHours: number;     // 超出阈值多少小时（未超载为 0）
}

/**
 * 空校验结果：所有错误为空 = 通过。
 * 给页面 @State 做初始值，避免用 undefined 联合类型
 * （ArkUI 的 @State 对联合类型做属性收窄不可靠）。
 */
export function emptyValidation(): ValidationResult {
  return {
    valid: true,
    nameError: '',
    hoursError: '',
    minutesError: '',
    actionError: '',
    deadlineError: ''
  };
}

/**
 * 空容量结果：0 投入、未超载。
 * 同样用于页面 @State 初始值；页面用 showCapacity 标记决定是否展示。
 */
export function emptyCapacity(): CapacityResult {
  return {
    currentHours: 0,
    newHours: 0,
    totalHours: 0,
    budgetHours: DEFAULT_WEEKLY_BUDGET_HOURS,
    thresholdHours: DEFAULT_WEEKLY_BUDGET_HOURS * OVERLOAD_FACTOR,
    overloaded: false,
    overloadHours: 0
  };
}

/**
 * 计算当前战线的周投入合计。
 *
 * 计入 ACTIVE 和 OBSERVATION 两种状态（对齐详细设计 6.2 CapacityChecker）：
 * - ACTIVE 线当然占用容量
 * - OBSERVATION 线虽然不进每日驾驶舱，但用户仍在为它投入时间，
 *   不计入的话就能靠「一直新增观察线」绕过容量校验——这违背 FR-1.5 的意图
 * - PAUSED / ARCHIVED 线不占用（暂停时冻结、归档已结束）
 *
 * 注意：这和 buildCards() 的过滤条件不同——那里只显示 ACTIVE，
 * 是「展示」口径；这里是「时间占用」口径。两个口径服务于不同目的，不要混用。
 */
export function weeklyLoad(goals: Goal[]): number {
  let sum: number = 0;
  for (const goal of goals) {
    if (goal.status === GoalStatus.ACTIVE || goal.status === GoalStatus.OBSERVATION) {
      sum += goal.weeklyBudgetHours;
    }
  }
  return sum;
}

/**
 * 容量校验（FR-1.5 / PRD 8.3）
 *
 * 关键点：超载不是「拒绝添加」，而是「给出降级选项」——
 * 这是 PRD 17.7 的明确要求（超预算时不直接拒绝）。
 * 所以这里只算结果、给数据，是否继续由用户决定。
 */
export function checkCapacity(
  goals: Goal[],
  newHours: number,
  budgetHours: number
): CapacityResult {
  const currentHours: number = weeklyLoad(goals);
  const totalHours: number = currentHours + newHours;
  const thresholdHours: number = budgetHours * OVERLOAD_FACTOR;
  const overloaded: boolean = totalHours > thresholdHours;
  return {
    currentHours: currentHours,
    newHours: newHours,
    totalHours: totalHours,
    budgetHours: budgetHours,
    thresholdHours: thresholdHours,
    overloaded: overloaded,
    overloadHours: overloaded ? totalHours - thresholdHours : 0
  };
}

/**
 * 目标类型自动判定（FR-1.4）
 *
 * 规则是按 PRD 四种战线的语义做的启发式判断：
 * - 有硬截止日期 → 硬截止型（DEADLINE）
 * - 名字/动作含「每天/每日/坚持/康复/拉伸」→ 每日刚性型
 * - 含「复习/背诵/记忆/诵读/单词」→ 记忆积累型
 * - 其余 → 项目复利型
 *
 * 注意这只是「建议值」：表单里用户可以手动覆盖，FR-1.4 要求允许覆盖。
 * 真正的 AI 判定在后续接入大模型时替换本函数，页面代码不用改。
 */
export function inferGoalType(name: string, action: string, hasDeadline: boolean): GoalType {
  if (hasDeadline) {
    return GoalType.DEADLINE;
  }
  const text: string = name + action;
  if (text.includes('每天') || text.includes('每日') || text.includes('坚持') ||
      text.includes('康复') || text.includes('拉伸') || text.includes('锻炼')) {
    return GoalType.DAILY_RIGID;
  }
  if (text.includes('复习') || text.includes('背诵') || text.includes('记忆') ||
      text.includes('诵读') || text.includes('单词')) {
    return GoalType.MEMORY;
  }
  return GoalType.PROJECT;
}

/**
 * 表单校验（FR-1.3 三问的输入约束）
 *
 * 逐项返回错误文案而不是只返回一个 boolean：
 * 页面可以精确地在每个输入框下方提示，而不是笼统说"输入有误"。
 */
export function validateForm(
  name: string,
  weeklyHours: number,
  dailyMinutes: number,
  action: string,
  deadline: string
): ValidationResult {
  const trimmedName: string = name.trim();
  const trimmedAction: string = action.trim();
  const trimmedDeadline: string = deadline.trim();

  let nameError: string = '';
  if (trimmedName.length === 0) {
    nameError = '请填写战线名称';
  } else if (trimmedName.length > 20) {
    nameError = '名称不超过 20 个字';
  }

  let hoursError: string = '';
  if (!Number.isFinite(weeklyHours) || weeklyHours < 0.5 || weeklyHours > 40) {
    hoursError = '每周投入需在 0.5 ~ 40 小时之间';
  }

  let minutesError: string = '';
  if (!Number.isFinite(dailyMinutes) || dailyMinutes < 5 || dailyMinutes > 240) {
    minutesError = '每日保底需在 5 ~ 240 分钟之间';
  }

  let actionError: string = '';
  if (trimmedAction.length === 0) {
    actionError = '请填写每日最小动作';
  } else if (trimmedAction.length > 60) {
    actionError = '动作描述不超过 60 个字';
  }

  let deadlineError: string = '';
  if (trimmedDeadline.length > 0 && !isDateString(trimmedDeadline)) {
    deadlineError = '日期格式应为 yyyy-MM-dd';
  }

  return {
    valid: nameError.length === 0 && hoursError.length === 0 &&
      minutesError.length === 0 && actionError.length === 0 && deadlineError.length === 0,
    nameError: nameError,
    hoursError: hoursError,
    minutesError: minutesError,
    actionError: actionError,
    deadlineError: deadlineError
  };
}

/**
 * 校验 yyyy-MM-dd 格式。
 * 只做格式校验（长度 + 分隔符 + 数字），不做真实日期校验（如 2 月 30 日），
 * 教学阶段够用；接入 DatePicker 后由控件保证合法日期。
 */
export function isDateString(value: string): boolean {
  if (value.length !== 10) {
    return false;
  }
  if (value.charAt(4) !== '-' || value.charAt(7) !== '-') {
    return false;
  }
  for (let i: number = 0; i < 10; i++) {
    if (i === 4 || i === 7) {
      continue;
    }
    const ch: string = value.charAt(i);
    if (ch < '0' || ch > '9') {
      return false;
    }
  }
  return true;
}
