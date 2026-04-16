export interface CurrentUser {
  id: number;
  email: string;
}

export async function fetchCurrentUser(): Promise<CurrentUser | null> {
  const res = await fetch("/api/me");
  const data = await res.json();
  return data.user ?? null;
}
