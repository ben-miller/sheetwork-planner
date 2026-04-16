import { Link, useSearchParams } from "react-router-dom";
import { getCsrfToken } from "../lib/csrf";

export default function RegisterPage() {
  const [searchParams] = useSearchParams();
  const error = searchParams.get("error");
  const csrf = getCsrfToken();

  return (
    <div className="min-h-screen flex flex-col items-center justify-center px-6 py-24 font-sans">
      <div className="w-full max-w-sm">
        <h1 className="text-2xl font-bold tracking-tight mb-6 text-center">Create account</h1>
        {error && (
          <p className="text-sm text-red-600 mb-4 text-center">
            That email is already registered.
          </p>
        )}
        <form method="post" action="/users/register" className="flex flex-col gap-3">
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
            Get started
          </button>
        </form>
        <div className="mt-4 text-center">
          <Link to="/users/log-in" className="text-sm text-gray-500 hover:text-gray-800 underline">
            Already have an account? Sign in
          </Link>
        </div>
      </div>
    </div>
  );
}
