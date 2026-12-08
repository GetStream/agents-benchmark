import React from "react";

interface InlineToken {
  key: string;
  node: React.ReactNode;
}

const INLINE_SOURCE =
  "(`[^`]+`|\\*\\*[^*]+\\*\\*|\\[[^\\]]+\\]\\([^)]+\\)|https?:\\/\\/[^\\s)<>]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}|(?:[a-z0-9-]+\\.)*kitebase\\.example(?:\\/[^\\s.,;!?)]*)?)";

function renderInline(text: string, prefix: string): React.ReactNode[] {
  const regex = new RegExp(INLINE_SOURCE, "g");
  const tokens: InlineToken[] = [];
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = regex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      tokens.push({
        key: `${prefix}-t-${idx++}`,
        node: text.slice(lastIndex, match.index),
      });
    }

    const token = match[0];
    if (token.startsWith("`") && token.endsWith("`")) {
      tokens.push({
        key: `${prefix}-c-${idx++}`,
        node: <code className="kb-inline-code">{token.slice(1, -1)}</code>,
      });
    } else if (token.startsWith("**") && token.endsWith("**")) {
      tokens.push({
        key: `${prefix}-b-${idx++}`,
        node: (
          <strong>{renderInline(token.slice(2, -2), `${prefix}-bi-${idx}`)}</strong>
        ),
      });
    } else if (token.startsWith("[")) {
      const linkMatch = /^\[([^\]]+)\]\(([^)]+)\)$/.exec(token);
      if (linkMatch) {
        const label = linkMatch[1];
        const rawHref = linkMatch[2].trim();
        const href =
          rawHref.startsWith("http://") ||
          rawHref.startsWith("https://") ||
          rawHref.startsWith("mailto:")
            ? rawHref
            : rawHref.includes("@")
              ? `mailto:${rawHref}`
              : `https://${rawHref}`;
        tokens.push({
          key: `${prefix}-l-${idx++}`,
          node: (
            <a
              className="kb-link"
              href={href}
              target={href.startsWith("mailto:") ? undefined : "_blank"}
              rel={href.startsWith("mailto:") ? undefined : "noreferrer"}
            >
              {label}
            </a>
          ),
        });
      } else {
        tokens.push({ key: `${prefix}-raw-${idx++}`, node: token });
      }
    } else if (token.includes("@") && !token.startsWith("http")) {
      tokens.push({
        key: `${prefix}-m-${idx++}`,
        node: (
          <a className="kb-link" href={`mailto:${token}`}>
            {token}
          </a>
        ),
      });
    } else {
      const cleanToken = token.replace(/[.,;!?]+$/, "");
      const trailing = token.slice(cleanToken.length);
      const href = cleanToken.startsWith("http")
        ? cleanToken
        : `https://${cleanToken}`;
      tokens.push({
        key: `${prefix}-u-${idx++}`,
        node: (
          <>
            <a
              className="kb-link"
              href={href}
              target="_blank"
              rel="noreferrer"
            >
              {cleanToken}
            </a>
            {trailing}
          </>
        ),
      });
    }

    lastIndex = match.index + token.length;
  }

  if (lastIndex < text.length) {
    tokens.push({
      key: `${prefix}-tail-${idx++}`,
      node: text.slice(lastIndex),
    });
  }

  return tokens.map((t) => <React.Fragment key={t.key}>{t.node}</React.Fragment>);
}

export function MarkdownBody({ content }: { content: string }) {
  const lines = content.replace(/\r\n/g, "\n").split("\n");
  const blocks: React.ReactNode[] = [];
  let i = 0;

  while (i < lines.length) {
    const trimmed = lines[i].trim();
    if (!trimmed) {
      i++;
      continue;
    }

    // Bullet list
    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^[-*•]\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^[-*•]\s+/, ""));
        i++;
      }
      blocks.push(
        <ul className="kb-list kb-ul" key={`ul-${i}`}>
          {items.map((item, idx) => (
            <li key={idx}>{renderInline(item, `ul-${i}-${idx}`)}</li>
          ))}
        </ul>,
      );
      continue;
    }

    // Ordered list
    if (/^\d+[.)]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+[.)]\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+[.)]\s+/, ""));
        i++;
      }
      blocks.push(
        <ol className="kb-list kb-ol" key={`ol-${i}`}>
          {items.map((item, idx) => (
            <li key={idx}>{renderInline(item, `ol-${i}-${idx}`)}</li>
          ))}
        </ol>,
      );
      continue;
    }

    // Heading (render as bold paragraph)
    if (/^#{1,6}\s+/.test(trimmed)) {
      const headingText = trimmed.replace(/^#{1,6}\s+/, "");
      blocks.push(
        <p className="kb-para kb-heading-inline" key={`h-${i}`}>
          <strong>{renderInline(headingText, `h-${i}`)}</strong>
        </p>,
      );
      i++;
      continue;
    }

    // Regular paragraph (group consecutive non-list, non-empty lines)
    const paraLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+[.)]\s+/.test(lines[i].trim()) &&
      !/^#{1,6}\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].trim());
      i++;
    }
    blocks.push(
      <p className="kb-para" key={`p-${i}`}>
        {renderInline(paraLines.join(" "), `p-${i}`)}
      </p>,
    );
  }

  return <div className="kb-markdown">{blocks}</div>;
}
