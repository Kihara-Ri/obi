// 旧稿仅在句末或明确的资料项前分行。书名、引文和括号内保留标点。
const items = /^(?:厂牌|编号|唱片编号|规格|收录|曲目|包装|附件|附赠|附有|附图|侧标|这份|品相|盘面|碟面|盒面|歌词本|制造地|(?:日本|德国|美国|英国|中国|韩国|法国|台湾|香港)制造|\d+\s*(?:CD|DVD|LP)\b)/i;
const pairs = new Map(Array.from('《「『（(【“').map((c, i) => [c, '》」』）)】”'[i]]));

export function listingLines(body: string): string[] {
  const lines: string[] = [];
  for (const line of body.split(/\r\n?|\n/)) {
    const stack: string[] = [];
    let start = 0;
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (pairs.has(c)) stack.push(pairs.get(c)!);
      else if (stack.at(-1) === c) stack.pop();
      if (stack.length) continue;
      const comma = '，,'.includes(c) && items.test(line.slice(i + 1).trimStart());
      if (!comma && !'。；！？'.includes(c)) continue;
      const part = line.slice(start, comma ? i : i + 1).trim();
      if (part) lines.push(part);
      start = i + 1;
    }
    const rest = line.slice(start).trim();
    if (rest) lines.push(rest);
  }
  return lines;
}
