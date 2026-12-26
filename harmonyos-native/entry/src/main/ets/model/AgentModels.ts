// Matches ios-native/Alma/Agents/AgentLaunch.swift. Command is display text only.
export interface ModelProblem {
  code: string
  command: string
  detail?: string
}

export function modelProblemText(modelCount: number, loading: boolean, problem?: ModelProblem): string {
  if (loading || modelCount > 0 || !problem || typeof problem.code !== 'string' ||
    !problem.code || typeof problem.command !== 'string' || !problem.command.trim()) {
    return ''
  }
  const command = problem.command.trim()
  switch (problem.code) {
    case 'missing':
      return `那边没有安装 ${command.split(' ')[0]}`
    case 'timeout':
      return `“${command}” 太久没有回应`
    case 'empty':
      return `“${command}” 没有列出任何模型`
    default: {
      const detail = typeof problem.detail === 'string' ? problem.detail : ''
      return `“${command}” 出错了` + (detail ? `: ${detail}` : '')
    }
  }
}
