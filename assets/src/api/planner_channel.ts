import { Socket, Channel } from 'phoenix'

export type PlannerPush = (event: string, payload: object) => void

export function joinPlannerChannel(startDate: string): { push: PlannerPush; leave: () => void } {
  const socket = new Socket('/socket')
  socket.connect()
  const channel: Channel = socket.channel(`planner:${startDate}`)
  channel.join()
    .receive('error', (err) => console.error('planner channel join error', err))
    .receive('timeout', () => console.error('planner channel join timeout'))

  const push: PlannerPush = (event, payload) => {
    console.log('[planner]', event, payload)
    channel.push(event, payload)
      .receive('ok', () => console.log('[planner] ok', event))
      .receive('error', (err) => console.error('[planner] error', event, err))
  }

  const leave = () => {
    channel.leave()
    socket.disconnect()
  }

  return { push, leave }
}
