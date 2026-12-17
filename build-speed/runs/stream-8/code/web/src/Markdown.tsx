import React from "react";

function renderInline(text: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  // Matches: inline code `...`, markdown link [label](url), bold **...**, italic *...*, bare email or url
  const tokenRegex =
    /(`[^`]+`)|(\[[^\]]+\]\((https?:\/\/[^\s)]+|mailto:[^\s)]+)\))|(\*\*[^*]+\*\*)|(\*[^*\n]+\*)|([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})|(https?:\/\/[^\s<>()]+)|(\b(?:app\.|status\.|developers\.)?kitebase\.example(?:\/[^\s.,;:!?)]*)?)/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let key = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const [full, code, mdLink, mdHref, bold, italic, email, httpUrl, kiteUrl] = match;

    if (code) {
      nodes.push(
        <code key={key++} className="kb-inline-code">
          {code.slice(1, -1)}
        </code>,
      );
    } else if (mdLink && mdHref) {
      const label = mdLink.slice(1, mdLink.indexOf("]("));
      nodes.push(
        <a
          key={key++}
          className="kb-link"
          href={mdHref}
          target={mdHref.startsWith("mailto:") ? undefined : "_blank"}
          rel={mdHref.startsWith("mailto:") ? undefined : "noreferrer"}
        >
          {label}
        </a>,
      );
    } else if (bold) {
      nodes.push(<strong key={key++}>{renderInline(bold.slice(2, -2))}</strong>);
    } else if (italic) {
      nodes.push(<em key={key++}>{renderInline(italic.slice(1, -1))}</em>);
    } else if (email) {
      nodes.push(
        <a key={key++} className="kb-link" href={`mailto:${email}`}>
          {email}
        </a>,
      );
    } else if (httpUrl) {
      const cleanUrl = httpUrl.replace(/[.,;:!?)]+$/, "");
      const trailing = httpUrl.slice(cleanUrl.length);
      nodes.push(
        <a
          key={key++}
          className="kb-link"
          href={cleanUrl}
          target="_blank"
          rel="noreferrer"
        >
          {cleanUrl}
        </a>,
      );
      if (trailing) nodes.push(trailing);
    } else if (kiteUrl) {
      nodes.push(
        <a
          key={key++}
          className="kb-link"
          href={`https://${kiteUrl}`}
          target="_blank"
          rel="noreferrer"
        >
          {kiteUrl}
        </a>,
      );
    } else {
      nodes.push(full);
    }

    lastIndex = match.index + full.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export function MarkdownMessage({ text }: { text: string }) {
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  const blocks: React.ReactNode[] = [];
  let i = 0;
  let key = 0;

  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();

    if (!trimmed) {
      i++;
      continue;
    }

    // Fenced code block
    if (trimmed.startsWith("```")) {
      const codeLines: string[] = [];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith("```")) {
        codeLines.push(lines[i]);
        i++;
      }
      if (i < lines.length) i++;
      blocks.push(
        <pre key={key++} className="kb-code-block">
          <code>{codeLines.join("\n")}</code>
        </pre>,
      );
      continue;
    }

    // Markdown table
    if (
      trimmed.includes("|") &&
      i + 1 < lines.length &&
      /^\s*\|?[\s:-]+\|[\s|:-]*$/.test(lines[i + 1])
    ) {
      const parseRow = (row: string) =>
        row
          .trim()
          .replace(/^\|/, "")
          .replace(/\|$/, "")
          .split("|")
          .map((cell) => cell.trim());

      const headers = parseRow(line);
      i += 2;
      const rows: string[][] = [];
      while (i < lines.length && lines[i].trim().includes("|")) {
        rows.push(parseRow(lines[i]));
        i++;
      }
      blocks.push(
        <div key={key++} className="kb-table-wrap">
          <table className="kb-table">
            <thead>
              <tr>
                {headers.map((h, idx) => (
                  <th key={idx}>{renderInline(h)}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r, rIdx) => (
                <tr key={rIdx}>
                  {r.map((cell, cIdx) => (
                    <td key={cIdx}>{renderInline(cell)}</td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>,
      );
      continue;
    }

    // Heading
    const headingMatch = /^(#{1,4})\s+(.+)$/.exec(trimmed);
    if (headingMatch) {
      blocks.push(
        <p key={key++} className="kb-md-heading">
          {renderInline(headingMatch[2])}
        </p>,
      );
      i++;
      continue;
    }

    // Unordered list
    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^[-*•]\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^[-*•]\s+/, ""));
        i++;
      }
      blocks.push(
        <ul key={key++} className="kb-list kb-ul">
          {items.map((item, idx) => (
            <li key={idx}>{renderInline(item)}</li>
          ))}
        </ul>,
      );
      continue;
    }

    // Ordered list
    if (/^\d+\.\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+\.\s+/, ""));
        i++;
      }
      blocks.push(
        <ol key={key++} className="kb-list kb-ol">
          {items.map((item, idx) => (
            <li key={idx}>{renderInline(item)}</li>
          ))}
        </ol>,
      );
      continue;
    }

    // Paragraph (collect consecutive non-special lines)
    const paraLines: string[] = [trimmed];
    i++;
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !lines[i].trim().startsWith("```") &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+\.\s+/.test(lines[i].trim()) &&
      !/^#{1,4}\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].trim());
      i++;
    }
    blocks.push(
      <p key={key++} className="kb-paragraph">
        {renderInline(paraLines.join(" "))}
      </p>,
    );
  }

  return <div className="kb-markdown">{blocks}</div>;
}
