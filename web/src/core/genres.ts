// MusicBrainz 风格名（英文小写）→ 中文。常见的才译，没收录的原样显示（找专辑详情的风格标签用）。
const ZH: Record<string, string> = {
  rock: '摇滚', pop: '流行', jazz: '爵士', blues: '蓝调', folk: '民谣', country: '乡村', classical: '古典', soul: '灵魂乐',
  funk: '放克', 'r&b': 'R&B', 'hip hop': '嘻哈', electronic: '电子', ambient: '氛围', house: '浩室', techno: '高科技舞曲',
  'synth-pop': '合成器流行', 'new wave': '新浪潮', 'post-punk': '后朋克', punk: '朋克', 'punk rock': '朋克摇滚',
  'hard rock': '硬摇滚', 'progressive rock': '前卫摇滚', 'art rock': '艺术摇滚', 'psychedelic rock': '迷幻摇滚',
  'alternative rock': '另类摇滚', 'indie rock': '独立摇滚', 'indie pop': '独立流行', 'shoegaze': '自赏', 'dream pop': '梦幻流行',
  'noise rock': '噪音摇滚', 'post-rock': '后摇', 'math rock': '数学摇滚', 'grunge': '垃圾摇滚', 'glam rock': '华丽摇滚',
  'heavy metal': '重金属', 'thrash metal': '鞭挞金属', 'death metal': '死亡金属', 'black metal': '黑金属', 'doom metal': '厄运金属',
  'progressive metal': '前卫金属', 'drone': '持续音', 'experimental': '实验', 'noise': '噪音', 'industrial': '工业',
  'j-pop': 'J-Pop', 'city pop': '城市流行', 'kayōkyoku': '歌谣曲', 'enka': '演歌', 'anime': '动画', 'soundtrack': '原声',
  'singer-songwriter': '创作歌手', 'krautrock': '德国泡菜摇滚', 'trip hop': '神游舞曲', 'disco': '迪斯科', 'reggae': '雷鬼',
  'gothic rock': '哥特摇滚', 'darkwave': '暗潮', 'space rock': '太空摇滚', progressive: '前卫', 'acid rock': '酸性摇滚',
  'avant-garde': '先锋', 'baroque pop': '巴洛克流行', 'jazz fusion': '爵士融合', 'fusion': '融合', 'blues rock': '蓝调摇滚', 'soft rock': '软摇滚',
  'pop rock': '流行摇滚', 'folk rock': '民谣摇滚', 'classic rock': '经典摇滚', 'folk pop': '民谣流行', 'electropop': '电子流行', 'idm': 'IDM', 'free jazz': '自由爵士', 'bossa nova': '波萨诺瓦', 'mpb': 'MPB', 'new age': '新世纪', 'world': '世界音乐', 'latin': '拉丁', 'metal': '金属',
};
export const genreName = (g: string) => ZH[g.toLocaleLowerCase()] ?? g;
