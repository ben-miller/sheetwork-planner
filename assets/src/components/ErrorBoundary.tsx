import { Component, type ReactNode } from "react";

type Props = { children: ReactNode };
type State = { crashed: boolean };

export class ErrorBoundary extends Component<Props, State> {
  state: State = { crashed: false };

  componentDidCatch(error: Error) {
    fetch("/api/log-error", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ message: String(error), stack: error.stack ?? "" }),
    }).catch(() => {});
  }

  static getDerivedStateFromError(): State {
    return { crashed: true };
  }

  render() {
    if (this.state.crashed) {
      return (
        <div style={{ padding: "2rem", fontFamily: "monospace", color: "red" }}>
          Something went wrong. Check the backend log.
        </div>
      );
    }
    return this.props.children;
  }
}
