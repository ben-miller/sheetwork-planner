declare module "phoenix" {
  interface Push {
    receive(event: string, cb: (payload: unknown) => void): Push;
  }

  export class Socket {
    constructor(endPoint: string, opts?: Record<string, unknown>);
    connect(): void;
    disconnect(): void;
    channel(topic: string, params?: Record<string, unknown>): Channel;
  }

  export class Channel {
    join(): Push;
    leave(): void;
    on(
      event: string,
      callback: (payload: Record<string, unknown>) => void,
    ): void;
    push(event: string, payload: Record<string, unknown>): Push;
  }
}
