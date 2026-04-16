export default function LandingPage() {
  return (
    <div className="min-h-screen flex flex-col items-center justify-center px-6 py-24 text-center font-sans">
      <h1 className="text-4xl font-bold tracking-tight mb-4">Sheetwork</h1>
      <p className="text-base text-gray-500 max-w-sm mb-8 leading-relaxed">
        Turn your routines into print-ready weekly planning sheets.
      </p>
      <div className="flex gap-3">
        <a
          href="/users/register"
          className="px-5 py-2 bg-black text-white text-sm rounded hover:opacity-80 transition-opacity"
        >
          Get started
        </a>
        <a
          href="/users/log-in"
          className="px-5 py-2 border border-gray-300 text-sm rounded hover:bg-gray-50 transition-colors"
        >
          Sign in
        </a>
      </div>
    </div>
  );
}
