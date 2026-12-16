// Convert the supported stroke-only JSX subset to scalable template assets.
export function icons(source,output){
  for(const name of ['ListViewIco','CardViewIco']){
    const match=source.match(new RegExp('export const '+name+' = \\(\\s*(<svg[^]*?</svg>)\\s*\\);'))
    if(!match || !match[1].includes('stroke="currentColor"') || /[{}]|<(?!svg|rect|path|\/svg)/.test(match[1]))throw Error(name)
    const svg=match[1].replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ')
      .replace(/ (className|aria-hidden|focusable)="[^"]*"/g,'').replace('currentColor','#000000')
      .replace('strokeWidth','stroke-width').replace('strokeLinecap','stroke-linecap').replace('strokeLinejoin','stroke-linejoin')
    const path='Obi/Assets.xcassets/Web'+name+'.imageset/'
    output(path+name+'.svg',svg+'\n')
    output(path+'Contents.json',JSON.stringify({images:[{filename:name+'.svg',idiom:'universal'}],
      info:{author:'xcode',version:1},properties:{'preserves-vector-representation':true,'template-rendering-intent':'template'}},null,2)+'\n')
  }
}
