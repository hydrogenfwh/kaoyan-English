# Kaoyan English · 第一阶段 MVP

原生 SwiftUI 考研英语个人知识库。iOS 17+，默认离线运行，系统 SQLite，无第三方运行时依赖、账号、服务器、AI 接口或自动上传。

## 打开与运行

项目根目录：`/Users/hydrogen/Documents/ChatGPT/帖子整理/KaoyanEnglish`

工程：`KaoyanEnglish.xcodeproj`，共享 Scheme：`KaoyanEnglish`。

1. 用 Xcode 打开工程，选择 iPhone Simulator，点击 Run。
2. 全新空资料库首次启动时自动加入此前整理的三篇原文及相应资料；已有资料库不会自动导入或覆盖。可在首页手动选择“导入已整理的三篇文章”。
3. 在词汇库收藏、编辑、搜索或筛选；在题库打开改编文章，选择阅读单选题并提交；在写作库查看跨主题表达。
4. 导入自己的资料时，点击“导入学习资料”，在文件选择器中选择一个或多个 JSON。也可从其他 App 打开 JSON。
5. 真机运行需在 Xcode Signing & Capabilities 选择自己的开发团队；模拟器构建不需要开发者账号。

最低部署版本为 iOS 17。本机只有 iOS 26.5 Simulator runtime；未在 iOS 17 runtime 或实体 iPhone 上验证。

## 本阶段功能

- 五个原生 Tab：首页、原文、词汇库、模拟题库、写作库，支持系统深色模式和动态字体。
- 三个 SQLite 文件、稳定 UUID、原文与改编文关系、多来源追踪。
- 词汇支持搜索单词和中英文释义，表达支持中英文搜索，二者均支持主题筛选、收藏；词汇难度筛选；默认十类主题，可在编辑页新增主题。
- 导入后可手工新增词汇/表达（必须选择已有文章），编辑和删除；文章可编辑正文/标题/主题；题目提交后可编辑，避免通过编辑入口提前泄露答案。
- 文章、题目、来源、词汇和表达的新增由 JSON 导入服务处理；服务层提供主要知识实体的更新/删除接口。引用中的文章不能被误删。
- 阅读理解单选题：独立选项状态、保存提交、正确性判断、解析/原文依据/干扰项分析、重新练习、答题记录持久化。
- 其他七种题型已具备模型与展示，可文本作答后对照参考答案自评，未实现专门的排序/拖拽/作文评分交互。
- 完整备份、JSON 内容导出、成功导入历史、SQLite/外键/跨库引用检查。

## 项目结构

```text
KaoyanEnglish.xcodeproj/             Xcode 工程及共享 Scheme
KaoyanEnglish/
  App/                              入口、Tab、Info.plist
  Models/                           Codable 模型、答题状态
  Views/                            首页、词汇、题库、写作、导入、公共视图
  ViewModels/                       主线程 UI 状态和后台串行 actor
  Services/Database/                SQLite 封装、迁移、CRUD、跨库关联
  Services/Import/                  解码、字段与引用完整校验
  Services/Backup/                  SQLite Backup API、备份验证与恢复
  Utilities/                        JSON 编码、归一化、时间、错误
  Resources/                        Schema 和完整示例
KaoyanEnglishTests/                 XCTest
Support/                            无第三方依赖的工程/资源生成器及测试脚本
Package.swift                       独立运行核心 XCTest
Build/                              本机日志、派生数据和隔离模拟器（不应提交）
tmp/                                本地测试临时数据库（不应提交）
FILE_MANIFEST.txt                   实际交付源码文件清单
```

额外提供 Swift Package，是为了在没有可用模拟器时也能真实运行持久化和导入测试。App 与 Package 使用同一份核心代码，不维护两套实现。Apple SDK 已提供 SQLite3 模块，不再增加自定义 SQLite 模块。

## JSON 格式

- Schema：`KaoyanEnglish/Resources/learning-package.schema.json`
- 完整示例：`KaoyanEnglish/Resources/sample-package.json`
- 当前版本：`schema_version: "1.0"`，UTF-8，支持中文与英文。
- 顶层必填：`schema_version`、`package_id`、`created_at`、`sources`、`articles`、`vocabulary`、`questions`、`writing_expressions`。无内容的数组写 `[]`。
- 包和实体 ID 均为小写 UUID，生成后保持稳定；同包内实体 ID 全局唯一，不能跨实体类型重用。
- `created_at` 等时间使用带时区的 ISO-8601；可选实体时间缺失时采用导入时间。
- 可选字符串/数组可省略或为 `null`。缺失的难度为未提供，主题为空；难度取值 1–5。主题不限制在默认十类。
- 未知附加字段忽略，以保留扩展空间；未知 schema_version 明确拒绝，未来在版本分发层加入转换器。
- 单个文件最大 20 MB，最多 50,000 个实体。JSON Schema 描述形状；应用额外校验 ID、跨实体引用、日期、答案、唯一性及冲突。

### 实体字段

| 数组 | 必填字段 | 可选字段 |
| --- | --- | --- |
| sources | id, title | url（http/https）, note |
| articles | id, title, body, kind（original/adapted） | source_id, original_article_id, theme, created_at |
| vocabulary | id, expression, meaning, source_article_ids | phonetic, english_definition, original_sentence, sentence_translation, collocations, uncommon_meaning, difficulty, topics, writing_value, created_at, updated_at |
| questions | id, article_id, type, stem, correct_answer, explanation, provenance | options（对象数组：id/text）, evidence, distractor_analysis（选项 ID→分析）, tested_skill, difficulty, created_at |
| writing_expressions | id, expression, meaning, source_article_ids | topics, expression_type, context, original_sentence, essay_sentence, translation, alternatives, usage_notes, created_at |

`adapted` 文章必须用 `original_article_id` 指向另一篇 `original` 文章；原始文章不能再指向上游文章。词汇和表达至少关联一篇文章；来源引用可以指向同一文件、同批次前面的文件或库中已有记录。不能引用尚未导入的后续包；按原文包在前、衍生包在后的顺序导入，或合并成单个包。

题型标识：`reading_single_choice`、`cloze`、`seven_choose_five`、`ordering`、`heading_match`、`translation`、`practical_writing`、`essay_writing`。所有题目必须含 `provenance: "original_simulation"`，UI 统一显示“原创模拟题”。阅读单选题至少两个选项，选项 ID 唯一，`correct_answer` 必须等于其中一个选项 ID，例如 `"C"`。

### 可以交给 ChatGPT 的生成要求

> 请按随附 learning-package.schema.json 生成 UTF-8 JSON 学习资料。使用 schema_version 1.0，为 package 和所有实体生成并保持小写 UUID；保留 sources、原文 articles、改编文及 original_article_id 关系。词汇/表达关联 source_article_ids，同词不同义分别列出。每个词汇尽量提供 phonetic 音标和 english_definition 英文释义，结合上下文给出准确含义。所有题目为原创模拟题，provenance 写 original_simulation。阅读题 correct_answer 写选项 ID，解释与证据分字段保存。只输出一个可解析的 JSON 文件，不使用 Markdown 围栏，不编造来源网址。内容不确定的可选字段省略。

应用只读取用户选择的文件，不直接访问 ChatGPT 私有聊天记录。

## 去重与导入安全

- 单个包先解码并完成字段、文章关系、选项、全局 ID 和内容冲突校验，再写入。
- 多文件导入由一个外层事务包裹，各包依次验证；后续文件失败时，前面文件在事务中的写入也全部回滚。只有整个批次成功才发布 UI 结果。
- package_id 是不可变身份：首次导入保存规范化 JSON 的 SHA-256；相同 ID/相同内容重复导入跳过，内容改变则拒绝并要求使用新 ID。重新导入不会恢复用户已经删除的词条。
- 词汇按“归一化词形 + 归一化释义”去重；表达按“归一化表达 + 实际含义”；题目按“文章 ID + 题型 + 归一化题干”。归一化做 Unicode 兼容组合、大小写/宽度折叠、空白折叠；不做词干提取或语义推断。
- 同词不同义可以并存。重复词汇如有不同来源或例句则保留独立记录，并在界面按词条汇总；完全相同的记录可共用别名。写作表达沿用原有来源合并规则。重复题目保留首次内容和已有答题记录。
- 相同实体 ID 指向不同去重身份时拒绝覆盖。修改已有学习资料请用编辑功能；新内容使用新的实体 UUID。
- 失败以用户可读错误报告展示；不记录为成功导入，不留下半成品。成功结果包含新增三类数量、去重数量、失败数量（全有或全无模式下为 0）、时间；重复包显示首次导入时间。

### 三库事务与崩溃恢复

App 使用一条 SQLite 连接，将 `questions.sqlite` 作为磁盘主库，以 ATTACH 挂接 `vocabulary.sqlite` 和 `writing.sqlite`。三个文件都强制并验证 `journal_mode=DELETE`，`synchronous=FULL`，开启外键检查；导入用 `BEGIN IMMEDIATE`，嵌套批量导入用 SAVEPOINT。

这里依靠的是满足前提的 SQLite ATTACH 回滚日志/超级日志协议，**不是三个独立连接各自 COMMIT**，也不使用 WAL 跨库事务。异常执行 ROLLBACK；进程中断后，SQLite 在再次打开时处理热日志，随后应用执行完整性与跨库引用检查。不应在其他进程中同时直接编辑这些数据库，或切换 WAL。已测试“写入所有三个库后抛错”的整批回滚；未做断电/文件系统故障注入，因此不宣称经过硬件级故障验证。

## SQLite 表结构

文件位于 App 沙盒 `Library/Application Support/KaoyanEnglish/`，真实路径由 FileManager 获取。iOS 文件保护使用 `completeUntilFirstUserAuthentication`，不自行上传。

三个文件均以 `PRAGMA user_version=2` 管理结构版本。迁移入口在 `DatabaseSchema.migrate`：版本 1 到 2 的词汇记录采用事务复制并保留旧表，未来按版本顺序添加显式事务迁移；遇到更高版本立即报错，不降级、不重建空库。

为兼顾稳定字段与未来扩展，每个实体使用**索引列 + 完整 Codable JSON payload**：音标、例句、释义细节、题目答案、解析、写作语境等完整字段均保存在 payload；常用身份、检索关联、主题、收藏单独建列/表。payload 使用上表字段命名，不是丢弃未建立独立 SQL 列的内容。

| 文件 | 表 | 列 / 约束 |
| --- | --- | --- |
| questions.sqlite | sources | id PK, payload NOT NULL |
| questions.sqlite | articles | id PK, title, body, kind, source_id FK→sources, original_article_id 延迟 FK→articles, payload |
| questions.sqlite | questions | id PK, article_id FK→articles, type, stem, dedup_key UNIQUE, payload |
| questions.sqlite | question_aliases | alias_id PK, entity_id FK→questions，级联删除 |
| questions.sqlite | import_history | package_id PK, digest, imported_at, payload（ImportReport） |
| questions.sqlite | attempts | id PK, question_id FK→questions，级联删除, payload（答案/当时判断/时间） |
| vocabulary.sqlite | vocabulary | id PK, expression, meaning, difficulty, dedup_key UNIQUE, favorite 0/1 CHECK, payload |
| vocabulary.sqlite | aliases | alias_id PK, entity_id FK→vocabulary，级联删除 |
| vocabulary.sqlite | article_links | entity_id FK→vocabulary，article_id；联合 PK |
| vocabulary.sqlite | topics | entity_id FK→vocabulary，topic；联合 PK，topic 索引 |
| writing.sqlite | expressions | id PK, expression, meaning, difficulty（预留，当前不用）, dedup_key UNIQUE, favorite 0/1 CHECK, payload |
| writing.sqlite | aliases | alias_id PK, entity_id FK→expressions，级联删除 |
| writing.sqlite | article_links | entity_id FK→expressions，article_id；联合 PK |
| writing.sqlite | topics | entity_id FK→expressions，topic；联合 PK，topic 索引 |

外键只约束同一文件内的表。`article_links.article_id` 的跨文件存在性由服务层在导入、编辑、删除和完整性检查时验证。来源文章的全局 ID 始终来自 questions.sqlite 的 articles；不是各库分别分配自增 ID。

## 备份、导出与恢复

首页“创建完整备份”使用 **SQLite Backup API**，不直接复制正在写入的数据库。串行锁排除本应用写入，读取事务固定快照；分别检查生成的数据库，将三个完整文件和各自 SHA-256 包装为 `.kaoyanbackup`（版本 1 的 JSON 容器，文件内容 Base64 编码）。收藏、答题记录、别名和导入历史都包含在内。临时文件仅存在于本次新建目录，完成或失败后清理。

“导出学习资料 JSON”仅导出学习内容，产生新 package_id，可再次导入；不包含收藏、答题记录或历史。不要把内容导出当作完整备份。

两种文件先生成在 App 的 Application Support/KaoyanEnglish/Exports，再由用户选择“保存到文件或分享”。仅留在 App 内的导出副本无法防止卸载丢失，需另存到 App 外。

基础恢复接口：

```swift
let data = try Data(contentsOf: backupURL)
try BackupService.restore(data, toNewDirectory: newDirectory)
let restored = try LibraryStore(directory: newDirectory)
try restored.checkIntegrity()
```

恢复先验证版本、白名单文件名及校验和，**只允许新目录**，绝不覆盖正在使用的数据库。实际恢复已有 App 数据的交互与切换流程尚未实现，不能将 .kaoyanbackup 当作普通学习 JSON 导入。恢复接口已经通过 XCTest 验证；下一阶段应提供用户可操作的完整恢复界面。

## 验证

环境：macOS 26.5、Xcode 26.6（17F113）、Swift 6.3.3；构建 SDK iOS Simulator 26.5；部署目标 iOS 17.0。

运行 `./Support/test.sh`：实际执行 macOS 核心 XCTest，然后编译 iOS App 和 iOS XCTest target。此脚本不自动启动模拟器，也不安装依赖。

测试使用每次新建的独立临时目录，完成后仅删除自己的目录。Swift Package 测试通过 `KAOYAN_TEST_ROOT` 定位到本项目 tmp，绝不使用正式 Application Support 数据库。

测试结果和模拟器验证详见 `VALIDATION.md`。主要覆盖：数据库初始化、读写/编辑/删除、同词不同义、语义键去重、多来源、跨主题、关联约束、JSON 导入/导出、重复 package_id、错误数据拒绝、跨库写入失败回滚、多文件整体回滚、完整备份与恢复/防覆盖/篡改拒绝、重启持久化、答题答案隐藏、未知版本拒绝。

构建时可能出现 Xcode 系统 XCTest 框架“已签名不剥离”以及无 AppIntents 的元数据提示；不影响构建。测试执行情况以日志为准，不把 build-for-testing 当作已在 iPhone Simulator 执行 XCTest。

## 已知限制与下一阶段

- 第一阶段没有 App 内完整备份恢复流程，只有经测试的安全恢复接口；优先补充恢复预览、确认和切换。
- 未在真机、iOS 17 runtime、真实 iCloud Drive/其他 App 分享场景中逐项验收；当前环境具备对应原生入口，但实际文件提供方行为需设备验证。
- 非阅读单选题仅展示/文本作答/自评，不自动评分。没有间隔重复、OCR 或 AI 自动处理。
- 本地搜索在后台载入快照后内存筛选，适合个人 MVP；大量数据应加入分页、FTS 和性能基准，仍保持三库与稳定 ID。
- 已使用测试构造的版本 1 数据验证升级；真实手机上的完整升级流程尚未执行。
- 全量备份在内存中打包，超大知识库应改为流式归档；导出副本暂不自动清理。App 图标暂使用系统默认占位，发布前补充正式图标和真机验收。

不包含登录、云服务、付费、社区、AI API、OCR、复杂动画或自动读取聊天记录。

词汇详情展示导入或手动编辑提供的 `phonetic` 和 `english_definition`，旧数据缺失字段仍可正常打开。应用不包含牛津词典词库，也不联网自动查询；重新导入重复词条不会覆盖原内容，如需补全已有记录请在编辑页填写。

## 原文和词汇整理（版本 2）

原文目录按文章分类筛选；原文详情关联原文及其改编文的词汇、表达和题目，改编题目显示所属文章。题库仅展示改编文；数据库中的原文和答题记录不删除。首页统计可跳转对应页面，导入历史只展示当时保存的时间、数量和资料包 ID，旧记录未保存的逐条明细显示不可用；新版记录每次导入的来源、文章、词汇、题目与写作表达及处理结果，最多保存 200 条。

词汇按原形在界面分组，底层保留每个词义来源记录、例句、收藏和旧字段。版本 1 数据在同一事务中复制到版本 2 记录表，旧表作为迁移存档保留；旧版已丢弃的重复导入例句无法恢复，历史一条记录关联多个来源时也无法推断每个例句属于哪一篇。不同释义措辞与词性分别显示；每份记录可单独编辑和删除。新导入的重复词义如果包含不同上下文会保存独立记录，不覆盖旧内容。

导入可选字段 `lemma`（原形）、`part_of_speech`（词性）、`word_family`（经确认的同根词组标识）和 `origin_id`（来源记录 ID）可辅助准确归类。应用离线使用有限的人工确认屈折形式表，不靠相似拼写猜测；不明确或未覆盖的形式保留独立词条，可编辑原形。相同的已确认同根词组或内置可靠词族用于展示关联，不合并词条。

版本 2 使用 vocabulary.sqlite 的 records、record_aliases、record_article_links、record_topics；原有 vocabulary、aliases、article_links、topics 保留为迁移存档，不作为当前数据来源。JSON 仍为 1.0，新增字段均为可选；备份包含这两组表，旧版本应用不应打开版本 2 数据库。

## 正文点词查阅

原文和改编文章正文会按当前词汇库和写作库的实际词形、表达进行离线匹配，以灰色虚线标注。点击后显示词汇音标、中英文释义或写作表达释义，并可收藏。匹配忽略英文大小写、要求完整词边界；重叠时同一位置的较长表达优先。未保存的屈折形式、占位表达或不同拼写不会猜测标注，须在词库中保存实际词形。旧文章的来源元数据仍保存于数据库及备份，仅隐藏页面中的文章来源区块；改编文章和写作表达可通过“查看原文”返回。

此前整理的三篇原文及学习资料已作为两个 JSON 资源提供。仅当库内文章、词汇、题目、表达和导入历史均为空时自动导入；已有数据永不因启动而覆盖或自动恢复。手动导入走原有校验、去重与事务流程。原帖所述事件和预测未独立核实；文章用于英语学习，不应视作事实确认。

## 导入明细兼容

新版导入记录保存逐项清单（最多 200 项，超出明确提示），区分新增、合并和新增语境；旧记录没有逐项信息时显示不可用，不反推历史数据。旧记录可直接解码，明细与原有汇总一起纳入数据库备份。词汇去重比较保留不同 origin_id，不丢失来源身份；只合并完全相同的释义。

### 阅读与复习

正文点虚线词可以查看释义；长按未收录的词，拖动选择范围后点“加入词库”，填写释义保存。Well-versed 将词条或写作表达收入词汇库右上角的“已掌握库”；详情可移回。掌握状态包含在完整数据库备份中。数据库版本 3 增加掌握状态表。

新资料可在原文 article 中填写可选的 `image_base64`（PNG 或 JPEG，解码后最多 3 MB）；图片随 JSON 导入、导出和备份。人口趋势图已按原文 ID 随 App 提供，已有文章可直接显示。正文只在阅读时整理排版，保留原始文本。

原文的可选 `figures` 数组可保存多张段落配图。每项含 `image_base64`，大小限制同单图，可附无障碍说明 `label`。`after_paragraph` 填写要插图的完整自然段，阅读页在唯一匹配的段落后显示图片。省略此字段、段落被编辑或出现多处匹配时，图片按数组顺序收于文末。旧版 App 仅识别单图字段，导入多图资料前请使用支持段落配图的版本。

首页“体验示例资料”读取 `KaoyanEnglish/Resources/sample-package.json`，用于体验导入与答题。日常学习资料在项目的 `LearningMaterials/`；最近导入可在首页“数据管理”展开。

打开正文的“点词即收”后，轻点未标注的英文词即可保存词形、例句和来源，再点虚线查看。短语可长按选中后点“快速收词”。标题同样支持选词与轻点收词。iOS 18 及以上会在收词后准备英中翻译，缺少语言包时由系统请求确认下载；准备好后按顺序补译。取消或失败时保留生词，可点“补上系统译文”重试。iOS 17 保留手动补义。手动释义和牛津词典截图仍可在编辑页使用。

快速收词在本机查询只读的 reading-lexicon.sqlite。美式 IPA 取自 ipa-dict 的 en_US 表；按原文词形查询，不把原形读音当作屈折词形的读音。英文释义使用 WordNet 3.0 每个匹配词性最多两条优先义，语境可辅助确定词性，参考义可在编辑页调整。少数已有文章中的专名与复合词有编辑补注。JSON 导入、手动新增和快速收词都会保留已填词性，留空时按原句和离线词典补全。已有词汇也会补缺。词性与对应词形的音标同排显示，如 `/ˈprɪstiːn/  adj.`。无法识别的词或短语显示“词性待补”，可在详情里点“编辑此词义与来源”填写。

资源生成脚本位于 Support/build_reading_lexicon.py。输入为 nltk/nltk_data 的 wordnet.zip（gh-pages 提交 550b6625bcef1f2abff2ff770a5a0d272c9c6b2a）和 open-dict-data/ipa-dict 的 data/en_US.txt（提交 972cd67dd5f96bc5660e28070cde26e3928abcd7）；随包授权见 KaoyanEnglish/Resources/ReadingLexicon-Licenses.txt。
