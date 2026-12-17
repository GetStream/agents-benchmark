import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";

// Linkify bare kitebase.example/... paths that aren't already inside markdown links or inline code.
function enrichLinks(text: string): string {
  // Split on inline code spans so we never modify code text.
  const parts = text.split(/(`[^`]*`)/g);
  return parts
    .map((part) => {
      if (part.startsWith("`") && part.endsWith("`")) return part;
      // Convert bare domain paths like kitebase.example/orders (not preceded by @, /, or ()
      return part.replace(
        /(?<![@/(\w])((?:[a-z0-9-]+\.)?kitebase\.example(?:\/[^\s.,;:!?)]*)?)/gi,
        (match) => `[${match}](https://${match})`,
      );
    })
    .join("");
}

export function MarkdownBody({ text }: { text: string }) {
  const prepared = enrichLinks(text);
  return (
    <div className="kb-markdown">
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          a: ({ href, children }) => (
            <a href={href} target="_blank" rel="noopener noreferrer">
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
