// Display ISO 3166-1 alpha-2 and MusicBrainz's release regions. The write boundary uses domain.region_code.
const REGION_CODES = `
AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR
GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP
KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT
MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW
SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG
UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW XE XU XW
`.trim().split(/\s+/u);

const codes = new Set(REGION_CODES);
const names = new Intl.DisplayNames('zh-Hans', {type: 'region'});
const special: Record<string, string> = {HK: '中国香港', TW: '中国台湾', MO: '中国澳门', XE: '欧洲', XW: '全球', XU: '地区待核对'};

export function regionCode(raw?: string): string {
  const code = (raw || '').trim().toUpperCase();
  return code === 'UK' ? 'GB' : codes.has(code) ? code : '';
}

export function regionName(raw?: string): string {
  const code = regionCode(raw);
  return code ? special[code] || names.of(code) || code : (raw || '').trim();
}

export function regionOption(code: string): string {
  return code === 'XU' ? special.XU : `${regionName(code)}（${code}）`;
}

const priority = ['JP', 'US', 'GB', 'XE', 'CN', 'HK', 'TW', 'XW'];
/** 具体的国家 / 地区（常用的排前面）；「地区待核对」不算一个地区，不在可选项里。 */
export const REGION_CHOICES = [...priority, ...REGION_CODES.filter(code => code !== 'XU' && !priority.includes(code))]
  .map(value => ({value, label: regionOption(value)}));
/** 已绑定版本的地区更正：留空 = 沿用资料库的地区。 */
export const REGION_OPTIONS = [{value: '', label: '沿用原地区'}, ...REGION_CHOICES];
