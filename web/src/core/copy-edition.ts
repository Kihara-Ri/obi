/** Version and Obi belong to the physical copy, not its MusicBrainz release. */
export function copyEditionLabel(pressing?: string, obi?: string): string {
  return [pressing?.trim(), obi?.trim()].filter(Boolean).join('·');
}

/** 侧标只在会带侧标的地区写明有无；别处本来就没有，只写确实带的。地区不明时照实写。 */
export function obiShown(region: string, obi?: string): string {
  const value = obi?.trim() ?? '';
  if (!value || value === '带侧标' || !region || region.includes('待核对')) return value;
  return /日本|韩国|俄罗斯|中国(?!澳门)/.test(region) ? value : '';
}
