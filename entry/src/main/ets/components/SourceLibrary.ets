import { detailSheet } from '../common/DetailSheet';
import { glassAction } from '../common/GlassAction';
import { SheetEntrance } from './SheetEntrance';
import { SourceEntry, viewedSources } from '../data/ViewedSources';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { palette } from '../common/Theme';

interface SourceGroup { name: string; file: string; count: number; }


@Component
export struct SourceLibrary {
  @Prop dark: boolean = true;
  onOpen: (url: string) => void = () => {};
  @State private opened: boolean = false;
  @State private groups: SourceGroup[] = [];
  @State private group: number = 0;
  private entries: SourceEntry[] = [];
  @State private filtered: SourceEntry[] = [];
  @State private query: string = '';
  @State private page: number = 0;
  @State private error: string = '';
  private revision: number = 0;
  private async read(file: string): Promise<string> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const data = await context.resourceManager.getRawFileContent('source-library/' + file);
    return new util.TextDecoder().decodeToString(data);
  }
  private async select(i: number): Promise<void> {
    const revision = ++this.revision;
    this.group = i; this.page = 0; this.query = ''; this.entries = []; this.filtered = []; this.error = '';
    try {
      const file = this.groups[i].file;
      const data = file ? JSON.parse(await this.read(file)) as SourceEntry[] : viewedSources();
      if (revision === this.revision) { this.entries = data; this.filterEntries(); }
    } catch (error) { if (revision === this.revision) { this.error = '未能读取来源目录'; } }
  }
  private async open(): Promise<void> {
    this.opened = true;
    try {
      this.groups = JSON.parse(await this.read('index.json')) as SourceGroup[];
      const recent: SourceGroup = { name: '最近读取的赛事', file: '', count: viewedSources().length };
      if (recent.count) { this.groups = [recent].concat(this.groups); }
      await this.select(Math.max(0, this.groups.findIndex((g: SourceGroup): boolean => g.name === '数据与许可')));
    } catch (error) { this.error = '未能读取来源目录'; }
  }
  private filterEntries(): void {
    const q = this.query.trim().toLowerCase();
    this.filtered = !q ? this.entries : this.entries.filter((e: SourceEntry): boolean => (e.label + ' ' + e.url + ' ' + e.credit).toLowerCase().includes(q));
  }
  @Builder
  private library() {
    SheetEntrance() { this.libraryContent() }
  }

  @Builder
  private libraryContent() {
    Column({ space: 8 }) {
      if (this.groups.length) {
        Select(this.groups.map((g: SourceGroup): SelectOption => ({ value: g.name })))
          .value(this.groups[this.group].name).selected(this.group).height(44).width('100%').onSelect((i: number) => { this.select(i); })
        TextInput({ placeholder: '搜索本组的分站、素材或域名', text: this.query }).onChange((q: string) => { this.query = q; this.page = 0; this.filterEntries(); })
      }
      if (this.error) { Text(this.error).fontColor(palette(this.dark).text) }
      Scroll() {
        Column({ space: 10 }) {
          if (this.groups[this.group]?.name === '数据与许可') {
            Text('中文字体使用未来荧黑，西文正文使用 Titillium Web，手写标题使用 Northwell Clean Alt。').fontSize(14).fontColor(palette(this.dark).secondary)
          }
          ForEach(this.filtered.slice(this.page*30,(this.page+1)*30), (e: SourceEntry) => {
            Button() {
              Column({ space: 2 }) {
                Text(e.label).width('100%').fontSize(15).fontColor(palette(this.dark).text)
                Text(e.credit || e.url.split('/')[2]).width('100%').fontSize(12).fontColor(palette(this.dark).secondary)
              }.padding(10)
            }.type(ButtonType.Normal).width('100%').height('auto').backgroundColor(palette(this.dark).surface).onClick(() => this.onOpen(e.url))
          }, (e: SourceEntry) => e.label + e.url + e.credit)
        }.width('100%')
      }.layoutWeight(1)
      Row({ space: 12 }) {
        Button('上一页').enabled(this.page > 0).onClick(() => { this.page--; })
        Text((this.page + 1) + ' / ' + Math.max(1,Math.ceil(this.filtered.length/30))).fontColor(palette(this.dark).text)
        Button('下一页').enabled((this.page+1)*30 < this.filtered.length).onClick(() => { this.page++; })
      }
    }.width('100%').height('100%').padding(16)
  }
  build() {
    Button('数据来源与许可').height(48).width('100%').fontColor(palette(this.dark).text).attributeModifier(glassAction(this.dark))
      .onClick(() => { this.open(); }).bindSheet($$this.opened, this.library, detailSheet(this.dark, '数据来源与许可'))
  }
}
