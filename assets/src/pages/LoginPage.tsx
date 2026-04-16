import { useState } from "react";
import { Link, useParams, useSearchParams } from "react-router-dom";
import { getCsrfToken } from "../lib/csrf";

function AuthShell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="min-h-screen flex flex-col items-center justify-center px-6 py-24 font-sans">
      <div className="w-full max-w-sm">
        <h1 className="text-2xl font-bold tracking-tight mb-6 text-center">{title}</h1>
        {children}
      </div>
    </div>
  );
}

export default function LoginPage() {
  const { token } = useParams<{ token?: string }>();
  const [searchParams] = useSearchParams();
  const [showMagicLink, setShowMagicLink] = useState(false);
  const csrf = getCsrfToken();

  const error = searchParams.get("error");
  const sent = searchParams.get("sent");
  const expired = searchParams.get("expired");

  if (token) {
    return (
      <AuthShell title="Confirm sign in">
        <p className="text-sm text-gray-500 mb-6 leading-relaxed text-center">
          Click below to complete your sign in.
        </p>
        <form method="post" action="/users/log-in">
          <input type="hidden" name="_csrf_token" value={csrf} />
          <input type="hidden" name="user[token]" value={token} />
          <button
            type="submit"
            className="w-full px-4 py-2 bg-black text-white text-sm rounded hover:opacity-80 transition-opacity"
          >
            Confirm sign in
          </button>
        </form>
      </AuthShell>
    );
  }

  if (sent) {
    return (
      <AuthShell title="Check your email">
        <p className="text-sm text-gray-500 mb-6 leading-relaxed text-center">
          If your email is in our system, you'll receive a sign-in link shortly.
        </p>
        <div className="text-center">
          <Link to="/users/log-in" className="text-sm text-gray-500 hover:text-gray-800 underline">
            Back to sign in
          </Link>
        </div>
      </AuthShell>
    );
  }

  if (showMagicLink) {
    return (
      <AuthShell title="Sign in with email">
        <p className="text-sm text-gray-500 mb-6 text-center">We'll send you a sign-in link.</p>
        <form method="post" action="/users/log-in" className="flex flex-col gap-3">
          <input type="hidden" name="_csrf_token" value={csrf} />
          <input
            name="user[email]"
            type="email"
            placeholder="Email"
            required
            autoFocus
            className="px-3 py-2 border border-gray-300 rounded text-sm focus:outline-none focus:border-gray-500"
          />
          <button
            type="submit"
            className="px-4 py-2 bg-black text-white text-sm rounded hover:opacity-80 transition-opacity"
          >
            Send link
          </button>
        </form>
        <div className="mt-4 text-center">
          <button
            onClick={() => setShowMagicLink(false)}
            className="text-sm text-gray-500 hover:text-gray-800 underline"
          >
            Sign in with password instead
          </button>
        </div>
      </AuthShell>
    );
  }

  return (
    <AuthShell title="Sign in">
      {error && (
        <p className="text-sm text-red-600 mb-4 text-center">Invalid email or password.</p>
      )}
      {expired && (
        <p className="text-sm text-red-600 mb-4 text-center">
          That link has expired. Request a new one below.
        </p>
      )}
      <form method="post" action="/users/log-in" className="flex flex-col gap-3">
        <input type="hidden" name="_csrf_token" value={csrf} />
        <input
          name="user[email]"
          type="email"
          placeholder="Email"
          required
          autoFocus
          className="px-3 py-2 border border-gray-300 rounded text-sm focus:outline-none focus:border-gray-500"
        />
        <input
          name="user[password]"
          type="password"
          placeholder="Password"
          required
          className="px-3 py-2 border border-gray-300 rounded text-sm focus:outline-none focus:border-gray-500"
        />
        <button
          type="submit"
          className="px-4 py-2 bg-black text-white text-sm rounded hover:opacity-80 transition-opacity"
        >
          Sign in
        </button>
      </form>
      <div className="mt-4 flex flex-col items-center gap-2">
        <button
          onClick={() => setShowMagicLink(true)}
          className="text-sm text-gray-500 hover:text-gray-800 underline"
        >
          Sign in with magic link
        </button>
        <Link to="/users/register" className="text-sm text-gray-500 hover:text-gray-800 underline">
          Create account
        </Link>
      </div>
    </AuthShell>
  );
}
