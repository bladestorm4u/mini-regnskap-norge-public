import React from "react";
import { createRoot } from "react-dom/client";
import NativeDashboard, { nativeAvailable } from "./NativeDashboard.jsx";
import AccountingDashboard from "./AccountingDashboard.jsx";
import "./styles.css";

class ErrorBoundary extends React.Component {
  constructor(props) {
    super(props);
    this.state = { hasError: false, error: null };
  }

  static getDerivedStateFromError(error) {
    return { hasError: true, error };
  }

  componentDidCatch(error, errorInfo) {
    console.error("UI Uncaught Error:", error, errorInfo);
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="flex min-h-screen w-full flex-col items-center justify-center bg-slate-50 p-6 text-slate-800">
          <div className="max-w-md rounded-2xl border border-rose-200 bg-white p-6 shadow-xl">
            <h2 className="text-lg font-semibold text-rose-600">Noe gikk galt under innlasting</h2>
            <p className="mt-2 text-sm text-slate-600">
              {this.state.error?.message || "Ukjent feil i grensesnittet."}
            </p>
            <div className="mt-4 flex gap-3">
              <button
                onClick={() => window.location.reload()}
                className="rounded-lg bg-blue-600 px-4 py-2 text-sm font-medium text-white hover:bg-blue-700"
              >
                Prøv på nytt
              </button>
              <button
                onClick={() => this.setState({ hasError: false, error: null })}
                className="rounded-lg border border-slate-200 px-4 py-2 text-sm font-medium text-slate-600 hover:bg-slate-50"
              >
                Lukk
              </button>
            </div>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}

createRoot(document.getElementById("root")).render(
  <React.StrictMode>
    <ErrorBoundary>
      {nativeAvailable ? <NativeDashboard /> : <AccountingDashboard />}
    </ErrorBoundary>
  </React.StrictMode>,
);
