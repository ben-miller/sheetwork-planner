import { Socket } from 'phoenix'
import type { Channel } from 'phoenix'
import type { Week } from '../types'

export type PlannerPush = (event: string, payload: object) => void

let _debug = false
export const dndDebug = () => _debug

export function joinPlannerChannel(
  startDate: string,
  onWeekUpdated?: (week: Week) => void
): { push: PlannerPush; leave: () => void } {
  const socket = new Socket('/socket')
  socket.connect()
  const channel: Channel = socket.channel(`planner:${startDate}`)
  channel.join()
    .receive('ok', ({ debug }: { debug: boolean }) => { _debug = debug })
    .receive('error', (err) => console.error('planner channel join error', err))
    .receive('timeout', () => console.error('planner channel join timeout'))

  channel.on('week_updated', ({ week }: { week: Week }) => onWeekUpdated?.(week))

  const push: PlannerPush = (event, payload) => {
    channel.push(event, payload)
      .receive('error', (err) => console.error('[planner] error', event, err))
  }

  const leave = () => {
    channel.leave()
    socket.disconnect()
  }

  return { push, leave }
}
