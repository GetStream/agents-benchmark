import ReactMarkdown from 'react-markdown';
import remarkGfm from 'remark-gfm';

interface MarkdownMessageProps {
  content: string;
}

function linkifyBareDomains(text: string): string {
  // Turn bare kitebase.example/path references (not already in a markdown link, email, or backticks) into markdown links
  const segments = text.split(/(`[^`]*`|\[[^\]]*\]\([^)]*\))/g);
  return segments
    .map((seg, idx) => {
      if (idx % 2 === 1) return seg;
      return seg.replace(
        /(?<![@/\w])((?:[a-z0-9-]+\.)*kitebase\.example(?:\/[^\s),.;:!?]*)?)/gi,
        (match) => `[${match}](https://${match})`
      );
    })
    .join('');
}

export function MarkdownMessage({ content }: MarkdownMessageProps) {
  const processed = linkifyBareDomains(content);

  return (
    <div className="markdown-body">
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          a: ({ href, children }) => {
            const isEmail = href?.startsWith('mailto:');
            return (
              <a
                href={href}
                target={isEmail ? undefined : '_blank'}
                rel={isEmail ? undefined : 'noopener noreferrer'}
              >
                {children}
              </a>
            );
          },
          code: ({ className, children, ...props }) => {
            const isBlock = Boolean(className?.includes('language-'));
            if (isBlock) {
              return (
                <code className={className} {...props}>
                  {children}
                </code>
              );
            }
            return (
              <code className="inline-code" {...props}>
                {children}
              </code>
            );
          },
        }}
      >
        {processed}
      </ReactMarkdown>
    </div>
  );
}
