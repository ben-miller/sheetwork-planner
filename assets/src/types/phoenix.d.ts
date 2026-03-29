declare module "phoenix" {
	export class Socket {
		constructor(endPoint: string, opts?: Record<string, unknown>);
		connect(): void;
		disconnect(): void;
		channel(topic: string, params?: Record<string, unknown>): Channel;
	}

	export class Channel {
		join(): {
			receive: (event: string, cb: (payload: unknown) => void) => Channel;
		};
		leave(): void;
		on(
			event: string,
			callback: (payload: Record<string, unknown>) => void,
		): void;
		push(event: string, payload: Record<string, unknown>): void;
	}
}
