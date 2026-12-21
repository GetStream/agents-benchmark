import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "@stream-io/stream-agents-react/styles.css";
import "./styles.css";
import { App } from "./App";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
