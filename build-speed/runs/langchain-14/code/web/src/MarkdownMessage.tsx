import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";

interface MarkdownMessageProps {
  content: string;
}

/**
 * Lightly enhances bare emails and bare kitebase.example URLs outside inline code
 * or existing markdown links so they render as clickable links.
 */
function preprocessMarkdown(raw: string): string {
  // Split by inline code spans (`...`) and existing markdown links ([...](...))
  const tokenPattern = /(`[^`]+`|\[[^\]]+\]\([^)]+\))/g;
  const parts = raw.split(tokenPattern);

  return parts
    .map((part, idx) => {
      // Odd indices are matched code spans or markdown links — leave untouched
      if (idx % 2 === 1) return part;

      // Auto-link bare emails
      let processed = part.replace(
        /(?<![\w.-/])([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})(?![\w.-])/g,
        "[$1](mailto:$1)"
      );

      // Auto-link bare kitebase.example URLs without scheme
      processed = processed.replace(
        /(?<![/@\w])((?:[a-z0-9-]+\.)?kitebase\.example(?:\/[^\s.,;!?)]*)?)/gi,
        "[$1](https://$1)"
      );

      return processed;
    })
    .join("");
}

export function MarkdownMessage({ content }: MarkdownMessageProps) {
  const prepared = preprocessMarkdown(content);

  return (
    <div className="markdown-body">
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          a: ({ href, children }) => (
            <a
              href={href}
              target={href?.startsWith("mailto:") ? undefined : "_blank"}
              rel={href?.startsWith("mailto:") ? undefined : "noopener noreferrer"}
            >
              {children}
            </a>
          ),
        }}
      >
        {prepared}
      </ReactMarkdown>
    </div>
  );
}
