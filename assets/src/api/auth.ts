export interface CurrentUser {
  id: number;
  email: string;
}

export interface MeResponse {
  user: CurrentUser | null;
  socket_token: string | null;
}

export async function fetchCurrentUser(): Promise<MeResponse> {
  const res = await fetch("/api/me");
  const data = await res.json();
  return { user: data.user ?? null, socket_token: data.socket_token ?? null };
}
