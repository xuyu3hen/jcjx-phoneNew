import '../../index.dart';
import 'package:jcjx_phone/models/progress.dart';
import 'dart:typed_data';
import 'package:video_player/video_player.dart';

/// 调查清单模块的统一日志。
/// 纯控制台输出，每行都带 tag 前缀（默认 [调查清单]，可覆盖）。
/// JSON 等长内容会逐行 debugPrint，避免 logcat 截断。
final _invLog = _InvLog._();

class _InvLog {
  _InvLog._();

  String _prefix(String level, String tag) {
    final ts = DateTime.now().toString().replaceRange(19, null, '');
    return '[$ts] [$level] [$tag] ';
  }

  /// 单行。tag 默认 [调查清单]，不同来源接口可传不同 tag 区分。
  void call(String msg, {String level = 'I', String tag = '调查清单'}) {
    debugPrint('${_prefix(level, tag)}$msg');
  }

  /// 多行（JSON 等）。header 打一条，body 逐行 debugPrint，每行都带前缀。
  void multi(String header, String body,
      {String level = 'I', String tag = '调查清单'}) {
    final p = _prefix(level, tag);
    debugPrint('$p$header');
    for (final line in body.split('\n')) {
      debugPrint('$p  $line');
    }
  }
}

class PlanListPage extends StatefulWidget {
  final RepairItem repairItem;
  final Map<String, dynamic>? shuntingItem;
  const PlanListPage({super.key, required this.repairItem, this.shuntingItem});
  @override
  _PlanListPageState createState() => _PlanListPageState();
}

class _PlanListPageState extends State<PlanListPage> {
  final logger = AppLogger.logger;
  List<Map<String, dynamic>> investigateList = [];
  List<Map<String, dynamic>> repairProcList = []; // 修程列表

  @override
  void initState() {
    super.initState();
    getMasInvestigate(widget.repairItem);
    getRepairProc();
  }

  // /subparts/repairProc/selectAll
  Future<void> getRepairProc() async {
    try {
      Map<String, dynamic> queryParametrs = {'pageNum': 0, 'pageSize': 0};
      var r =
          await ProductApi().getRepairProcMap(queryParametrs: queryParametrs);
      logger.i(r);

      // 处理返回的数据
      List<Map<String, dynamic>> rows = [];
      if (r != null) {
        if (r is Map && r.containsKey('rows')) {
          rows = List<Map<String, dynamic>>.from(r['rows'] ?? []);
        } else if (r is List) {
          rows = r.map((item) => item as Map<String, dynamic>).toList();
        }
      }

      if (!mounted) return;
      setState(() {
        repairProcList = rows;
      });
    } catch (e) {
      logger.e('[调查清单] 获取修程列表失败: $e');
    }
  }

  Future<void> getMasInvestigate(RepairItem item) async {
    try {
      Map<String, dynamic> queryParametrs = {};
      final shuntingCode = widget.shuntingItem?['shuntingCode']?.toString();
      if (shuntingCode != null && shuntingCode.isNotEmpty) {
        queryParametrs = {'code': shuntingCode};
      } else {
        queryParametrs = {'trainEntryCode': item.code};
      }
      _invLog('查询参数: $queryParametrs');
      var r =
          await ProductApi().getMasInestigate(queryParametrs: queryParametrs);

      // 修复类型转换错误，确保返回的是List类型
      List<Map<String, dynamic>> rows = [];
      if (r != null && r is List) {
        rows = r.map((item) => item as Map<String, dynamic>).toList();
      }

      _invLog('返回条数: ${rows.length}');
      for (int i = 0; i < rows.length; i++) {
        try {
          final pretty = const JsonEncoder.withIndent('  ').convert(rows[i]);
          _invLog.multi('第${i + 1}条完整数据:', pretty);
        } catch (e) {
          _invLog('第${i + 1}条（原始）: ${rows[i]}');
        }
      }

      // 并行补拉每条记录的详情接口（销售信息），把 repairTimes/kilometersTravelled 等补上
      final detailFutures = <Future<void>>[];
      for (final item in rows) {
        final code = item['masInformationCode']?.toString();
        if (code != null && code.isNotEmpty) {
          detailFutures.add(_fillSaleDetail(item, code));
        }
      }
      if (detailFutures.isNotEmpty) {
        _invLog('开始并行调 ${detailFutures.length} 个销售信息详情接口...');
        await Future.wait(detailFutures);
        _invLog('销售信息详情全部返回完毕');
      }

      if (!mounted) return;
      setState(() {
        investigateList = rows;
      });
    } catch (e) {
      _invLog('获取调查清单失败: $e', level: 'E');
      if (mounted) showToast('获取数据失败');
    }
  }

  /// 穿透多层包装找业务数据：
  /// 实际结构是  r → data → data → rows[0]  三层 data 嵌套
  Map<String, dynamic> _extractDetail(dynamic r) {
    if (r is! Map) return {};
    // 一路往里剥 data，直到找到含 rows 或含目标 key 的层
    dynamic cur = r;
    int depth = 0;
    while (cur is Map && depth < 5) {
      final m = cur as Map;
      // 命中：当前层已经有 repairTimes / kilometersTravelled
      if (m.containsKey('repairTimes') ||
          m.containsKey('kilometersTravelled')) {
        return Map<String, dynamic>.from(m);
      }
      // 有 rows → 取 rows[0]
      final rows = m['rows'];
      if (rows is List && rows.isNotEmpty && rows.first is Map) {
        final first = rows.first as Map;
        if (first.containsKey('repairTimes') ||
            first.containsKey('kilometersTravelled')) {
          return Map<String, dynamic>.from(first);
        }
        // rows[0] 虽不含目标 key 也先记下来（兜底）
        cur = first;
        depth++;
        continue;
      }
      // 还有内层 data → 继续剥
      final inner = m['data'];
      if (inner is Map) {
        cur = inner;
        depth++;
        continue;
      }
      break;
    }
    // 兜底：最后尝试过的那一层
    return cur is Map ? Map<String, dynamic>.from(cur as Map) : {};
  }

  /// 拉一条 masInformationCode 对应的销售信息详情，merge 到传入的 item Map 上
  Future<void> _fillSaleDetail(Map<String, dynamic> item, String code) async {
    try {
      _invLog('GET /dispatch/masSaleInformation/selectAll?code=$code',
          tag: '销售信息');
      final r = await ProductApi().getMasInformationList(
        queryParametrs: {'code': code},
      );
      try {
        final pretty = const JsonEncoder.withIndent('  ').convert(r);
        _invLog.multi(
            'GET /dispatch/masSaleInformation/selectAll?code=$code 返回:', pretty,
            tag: '销售信息');
      } catch (_) {
        _invLog('GET /dispatch/masSaleInformation/selectAll 返回（原始）: $r',
            tag: '销售信息');
      }
      // 兼容 data / data.rows[0] / 直接对象 三种常见包装
      Map<String, dynamic> detail = {};
      if (r is Map) {
        final d = r['data'];
        _invLog(
            'r.runtimeType=${r.runtimeType}, r.keys=${r.keys.toList()}, '
            'data.runtimeType=${d?.runtimeType}, data=${d is Map ? (d as Map).keys.toList() : d}',
            tag: '销售信息');
        if (d is Map) {
          final rows = d['rows'];
          if (rows is List && rows.isNotEmpty && rows.first is Map) {
            detail = Map<String, dynamic>.from(rows.first as Map);
            _invLog('取 data.rows[0], rows[0] keys=${detail.keys.toList()}',
                tag: '销售信息');
          } else {
            detail = Map<String, dynamic>.from(d);
            _invLog('取 data 本身, data keys=${detail.keys.toList()}',
                tag: '销售信息');
          }
        } else {
          detail = Map<String, dynamic>.from(r);
          _invLog('取 r 本身, r keys=${detail.keys.toList()}', tag: '销售信息');
        }
      }
      // 覆盖式 merge：销售信息接口是详情，repairTimes/kilometersTravelled 以它为准
      for (final k in detail.keys) {
        item[k] = detail[k];
      }
      _invLog('merge 后 item.keys=${item.keys.toList()}', tag: '销售信息');
      _invLog(
          'repairTimes=${item['repairTimes']} (type=${item['repairTimes'].runtimeType}), '
          'kilometersTravelled=${item['kilometersTravelled']} (type=${item['kilometersTravelled'].runtimeType})',
          tag: '销售信息');
    } catch (e) {
      _invLog('GET /dispatch/masSaleInformation/selectAll?code=$code 失败: $e',
          level: 'E', tag: '销售信息');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('调查清单'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            Navigator.pop(context);
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.wifi),
            onPressed: () {},
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: ListView.builder(
          itemCount: investigateList.length,
          itemBuilder: (context, index) {
            final item = investigateList[index];
            return Container(
              margin: const EdgeInsets.only(bottom: 16.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 编号
                    _buildFieldRow('编号', item['encode']),
                    const SizedBox(height: 8),

                    // 机型
                    _buildFieldRow('机型', item['typeName']),
                    const SizedBox(height: 8),

                    // 车号
                    _buildFieldRow('车号', item['trainNum']),
                    const SizedBox(height: 8),

                    // 故障现象
                    _buildFieldRow('故障现象', item['faultInformation']),
                    const SizedBox(height: 8),

                    // 故障类别
                    _buildFieldRow('故障类别', item['failureCategory']),
                    const SizedBox(height: 8),

                    // 故障时间
                    _buildFieldRow('故障时间', item['faultDate']),
                    const SizedBox(height: 8),

                    // 停留地点
                    _buildFieldRow('停留地点', item['trainLocation']),
                    const SizedBox(height: 8),

                    // 填报人
                    _buildFieldRow('填报人', item['reportUserName']),
                    const SizedBox(height: 8),

                    // 填报时间
                    _buildFieldRow('填报时间', item['createdTime']),
                    const SizedBox(height: 20),

                    // 操作按钮区域：派工、填报、查看（固定三个）
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _showDispatchDialog(context, item),
                          icon: const Icon(Icons.person_add),
                          label: const Text('派工'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFF59E0B),
                            foregroundColor: Colors.white,
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => _InvestigateEditPage(
                                  item: Map<String, dynamic>.from(item),
                                  repairProcList: repairProcList,
                                  onSaved: () {
                                    getMasInvestigate(widget.repairItem);
                                  },
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.edit_note),
                          label: const Text('填报'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _showDetailView(context, item),
                          icon: const Icon(Icons.visibility),
                          label: const Text('查看'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF2563EB),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFieldRow(String label, dynamic value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            '$label:',
            style: const TextStyle(
                fontSize: 15, color: Colors.grey, fontWeight: FontWeight.w500),
          ),
        ),
        Expanded(
          child: Text(
            value?.toString().isNotEmpty == true ? value.toString() : '-',
            style: const TextStyle(
                fontSize: 15, color: Colors.black87, height: 1.5),
          ),
        ),
      ],
    );
  }

  // 派工弹窗：选择调查部门/班组 + 调查人
  void _showDispatchDialog(BuildContext context, Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (ctx) => _DispatchDialog(
        investigateItem: item,
        onSaved: () async {
          await getMasInvestigate(widget.repairItem);
          if (ctx.mounted) Navigator.of(ctx).pop();
          if (context.mounted) showToast('派工成功');
        },
      ),
    );
  }

  // 查看详情方法：点击时同步等详情接口，确保字段一定有
  Future<void> _showDetailView(
      BuildContext context, Map<String, dynamic> item) async {
    final masInformationCode = item['masInformationCode']?.toString();
    _invLog(
        '========== 点击查看详情 encode=${item['encode']}, masInformationCode=$masInformationCode ==========');

    // 同步调销售信息接口，只取 repairTimes 和 kilometersTravelled
    dynamic repairTimesSale;
    dynamic kilometersTravelledSale;
    if (masInformationCode != null && masInformationCode.isNotEmpty) {
      try {
        final r = await ProductApi().getMasInformationList(
          queryParametrs: {'code': masInformationCode},
        );
        final rStr = r.toString();
        _invLog('【销售信息接口 raw 完整】$rStr');
        _invLog('【销售信息接口 runtimeType】${r.runtimeType}');
        if (r is Map) {
          _invLog('【销售信息接口 keys】${r.keys.toList()}');
          // 把所有 key 和值都 dump 出来，看看到底有没有 repairTimes
          for (final k in r.keys) {
            _invLog('【销售信息接口】  $k = ${r[k]} (type=${r[k]?.runtimeType})');
          }
        }
        final detail = _extractDetail(r);
        _invLog('【_extractDetail 结果 keys】${detail.keys.toList()}');
        repairTimesSale = detail['repairTimes'];
        kilometersTravelledSale = detail['kilometersTravelled'];
        _invLog(
            '【最终取值】repairTimesSale=$repairTimesSale (type=${repairTimesSale?.runtimeType})');
        _invLog(
            '【最终取值】kilometersTravelledSale=$kilometersTravelledSale (type=${kilometersTravelledSale?.runtimeType})');
      } catch (e) {
        _invLog('销售信息接口调用失败: $e', level: 'E');
      }
    }

    if (!context.mounted) return;

    final masInvestigateListRaw = item['masInvestigateListList'] ?? [];
    List<Map<String, dynamic>> subItems = [];
    if (masInvestigateListRaw is List) {
      subItems = masInvestigateListRaw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    final shuntingNoticeListRaw = item['shuntingNoticeList'] ?? [];
    List<Map<String, dynamic>> noticeList = [];
    if (shuntingNoticeListRaw is List) {
      noticeList = shuntingNoticeListRaw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    String pick(dynamic v, [String fallback = '']) {
      if (v == null) return fallback;
      final s = v.toString().trim();
      return s.isEmpty ? fallback : s;
    }

    final titleText =
        '${pick(item['typeName'])}-${pick(item['trainNum'])}-调查清单';

    Widget fieldCell(String label, dynamic value, {Color? valueColor}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            const SizedBox(height: 2),
            Text(pick(value),
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: valueColor ?? const Color(0xFF0F172A))),
          ],
        ),
      );
    }

    Widget sectionHeader(String title) {
      return Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 16,
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(title,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A))),
          ],
        ),
      );
    }

    // 通用表格：列头 + 行数据
    Widget dataTable(
      List<String> headers,
      List<List<String>> rows, {
      double? columnWidth,
    }) {
      if (rows.isEmpty) {
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE2E8F0)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Center(
            child: Text('暂无数据',
                style: TextStyle(color: Colors.grey, fontSize: 13)),
          ),
        );
      }
      return Container(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE2E8F0)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Table(
          columnWidths: {
            for (int i = 0; i < headers.length; i++)
              i: columnWidth != null
                  ? FixedColumnWidth(columnWidth)
                  : const FlexColumnWidth(1),
          },
          border: TableBorder.all(color: const Color(0xFFE2E8F0), width: 1),
          children: [
            // 表头
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
              children: headers
                  .map((h) => Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 8),
                        child: Text(h,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                                color: Color(0xFF334155)),
                            textAlign: TextAlign.center),
                      ))
                  .toList(),
            ),
            // 数据行
            ...rows.map((row) => TableRow(
                  children: row
                      .map((c) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                            child: Text(c,
                                style: const TextStyle(
                                    fontSize: 12.5, color: Color(0xFF0F172A)),
                                textAlign: TextAlign.center),
                          ))
                      .toList(),
                )),
          ],
        ),
      );
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Container(
            height: MediaQuery.of(ctx).size.height * 0.95,
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ===== 顶部标题栏 =====
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(titleText,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A))),
                            const SizedBox(height: 4),
                            Text('通知单号: ${pick(item['encode'])}',
                                style: const TextStyle(
                                    fontSize: 13, color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ===== 1. 基本信息 =====
                        sectionHeader('基本信息'),
                        // 故障现象（整行）
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('故障现象',
                                  style: TextStyle(
                                      fontSize: 12, color: Color(0xFF64748B))),
                              const SizedBox(height: 4),
                              Text(pick(item['faultInformation']),
                                  style: const TextStyle(
                                      fontSize: 14,
                                      color: Color(0xFF0F172A),
                                      height: 1.4)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        // 三列网格
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 0,
                          crossAxisSpacing: 0,
                          childAspectRatio: 3 / 1.4,
                          children: [
                            fieldCell('故障类别', item['failureCategory']),
                            fieldCell('故障时间', item['faultDate']),
                            fieldCell('停留地点', item['trainLocation']),
                            fieldCell('前次修程', repairTimesSale),
                            fieldCell('走行公里', kilometersTravelledSale),
                            fieldCell('机型', item['typeName']),
                          ],
                        ),

                        // ===== 2. 修程公里数（左窄）+ 调查时间（右） =====
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 左：修程公里数
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  sectionHeader('修程公里数'),
                                  _buildRepairKilometerTable(item,
                                      readOnly: true),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            // 右：调查时间
                            Expanded(
                              flex: 1,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  sectionHeader('调查时间'),
                                  fieldCell('调查时间', pick(item['reportTime'])),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // ===== 3. 调查部门/班组/人（底部三列） =====
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                                child: fieldCell(
                                    '调查部门', pick(item['repairProcDeptName']))),
                            Expanded(
                                child: fieldCell(
                                    '调查班组', pick(item['repairProcName']))),
                            Expanded(
                                child: fieldCell(
                                    '调查人', pick(item['reportUserName']))),
                          ],
                        ),

                        // ===== 4. 作业项列表（masInvestigateListList） =====
                        sectionHeader('作业项列表'),
                        dataTable(
                          [
                            '作业项点',
                            '二级作业项点',
                            '调查部门',
                            '调查组组',
                            '调查人',
                            '调查结果',
                            '调查时间',
                          ],
                          subItems
                              .map((s) => [
                                    pick(s['investigateTitle']),
                                    pick(s['investigateContent']),
                                    // 调查部门：用 repairProc 开头的字段，没有显示空
                                    pick(s['repairProcDeptName']),
                                    pick(s['teamName']),
                                    pick(s['reportUserName']),
                                    pick(s['investigateResult']),
                                    pick(s['reportTime']),
                                  ])
                              .toList(),
                        ),

                        // ===== 5. 签收情况（shuntingNoticeList） =====
                        if (noticeList.isNotEmpty) ...[
                          sectionHeader('签收情况'),
                          dataTable(
                            [
                              '调令发布人',
                              '发布时间',
                              '签收部门',
                              '签收人',
                              '签收时间',
                            ],
                            noticeList
                                .map((n) => [
                                      pick(n['applyUserName']),
                                      pick(n['applyTime']),
                                      pick(n['auditDeptName']),
                                      pick(n['auditUserName']),
                                      pick(n['auditTime']),
                                    ])
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 编辑调查内容弹窗
  void _showEditInvestigateDialog(
      BuildContext context, Map<String, dynamic> item) {
    final masInvestigateList = item['masInvestigateListList'] ?? [];
    List<Map<String, dynamic>> mappedList = [];
    // 安全地将List<dynamic>转换为List<Map<String, dynamic>>
    if (masInvestigateList is List) {
      mappedList = masInvestigateList
          .whereType<Map>()
          .map((item) => item as Map<String, dynamic>)
          .toList();
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(16.0),
            height: MediaQuery.of(context).size.height * 0.9,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '编辑调查内容',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 10),
                        // 基本信息展示
                        Text('编号: ${item['encode'] ?? ''}'),
                        const SizedBox(height: 8),
                        Text('故障现象: ${item['faultInformation'] ?? ''}'),
                        const SizedBox(height: 16),
                        // 修程公里数表格
                        _buildRepairKilometerTable(item),
                        const SizedBox(height: 16),
                        // 保存修程公里数按钮
                        Center(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              await _saveRepairKilometer(context, item);
                            },
                            icon: const Icon(Icons.save),
                            label: const Text('保存修程公里数'),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 24, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        // 调查内容列表
                        const Text(
                          '其他作业项点',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        if (mappedList.isEmpty)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20.0),
                              child: Text(
                                '暂无调查内容',
                                style:
                                    TextStyle(fontSize: 16, color: Colors.grey),
                              ),
                            ),
                          )
                        else
                          ...mappedList
                              .map((masItem) =>
                                  _buildInvestigateItemCard(context, masItem))
                              .toList(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 构建修程公里数表格
  Widget _buildRepairKilometerTable(Map<String, dynamic> item,
      {bool readOnly = false}) {
    return _RepairKilometerTableWidget(
      item: item,
      repairProcList: repairProcList,
      readOnly: readOnly,
      onDataChanged: () {
        // 数据变化时的回调，可以在这里处理
      },
    );
  }

  // 保存修程公里数
  Future<void> _saveRepairKilometer(
      BuildContext context, Map<String, dynamic> item) async {
    logger.i('保存修程公里数: ${item['masInvestigateProcList']}');
    try {
      final mainCode = item['code'] ?? item['encode'];
      if (mainCode == null || mainCode.toString().trim().isEmpty) {
        SmartDialog.showToast('调查单编号缺失，无法保存');
        return;
      }

      final rawList = item['masInvestigateProcList'];
      if (rawList == null || rawList is! List) {
        SmartDialog.showToast('修程公里数数据为空');
        return;
      }
      final masInvestigateProcList = rawList;

      SmartDialog.showLoading();

      List<Map<String, dynamic>> procListToSave = [];
      for (var proc in masInvestigateProcList) {
        if (proc == null || proc is! Map) continue;
        Map<String, dynamic> procMap = Map<String, dynamic>.from(proc);

        Map<String, dynamic> cleanProc = {
          'masInvestigateCode':
              procMap['masInvestigateCode'] ?? mainCode.toString(),
        };
        if (procMap['code'] != null) cleanProc['code'] = procMap['code'];
        if (procMap['repairProcCode'] != null &&
            procMap['repairProcCode'].toString().trim().isNotEmpty) {
          cleanProc['repairProcCode'] = procMap['repairProcCode'];
        }
        if (procMap['repairProcName'] != null &&
            procMap['repairProcName'].toString().trim().isNotEmpty) {
          cleanProc['repairProcName'] = procMap['repairProcName'];
        }
        if (procMap['repairTimes'] != null &&
            procMap['repairTimes'].toString().trim().isNotEmpty) {
          cleanProc['repairTimes'] = procMap['repairTimes'];
        }
        if (procMap['repairTimesCode'] != null &&
            procMap['repairTimesCode'].toString().trim().isNotEmpty) {
          cleanProc['repairTimesCode'] = procMap['repairTimesCode'];
        }
        if (procMap['repairKilometer'] != null) {
          cleanProc['repairKilometer'] = procMap['repairKilometer'];
        }
        if (procMap['repairDate'] != null &&
            procMap['repairDate'].toString().trim().isNotEmpty) {
          cleanProc['repairDate'] = procMap['repairDate'];
        }
        procListToSave.add(cleanProc);
      }

      if (procListToSave.isEmpty) {
        SmartDialog.dismiss();
        SmartDialog.showToast('没有可保存的修程公里数');
        return;
      }

      Map<String, dynamic> saveData = {
        'code': mainCode,
        'masInvestigateProcList': procListToSave,
        'encode': item['encode'],
        'trainEntryCode': item['trainEntryCode'],
        'masInvestigateListList': item['masInvestigateListList'],
      };

      logger.i('保存修程公里数数据: $saveData');

      await ProductApi().updateMasInvestigateList(saveData);

      SmartDialog.dismiss();
      SmartDialog.showToast('保存成功');

      await getMasInvestigate(widget.repairItem);
      if (context.mounted) Navigator.pop(context);
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('保存失败: $e');
      logger.e('保存修程公里数失败: $e');
    }
  }

  // 构建调查项卡片
  Widget _buildInvestigateItemCard(
      BuildContext context, Map<String, dynamic> masItem) {
    return _InvestigateItemCardWidget(
      masItem: masItem,
      onSave: (result, selectedMedia) async {
        await _saveInvestigateResult(context, masItem, result, selectedMedia);
      },
    );
  }

  // 保存调查结果
  Future<void> _saveInvestigateResult(
    BuildContext context,
    Map<String, dynamic> masItem,
    String result,
    List<XFile> selectedMedia,
  ) async {
    try {
      SmartDialog.showLoading();

      // 如果有新选择的媒体文件，先上传
      if (selectedMedia.isNotEmpty) {
        Map<String, dynamic> queryParametrs = {
          'code': masItem['code'],
        };
        logger.i('上传媒体参数：$queryParametrs');

        // 上传媒体到服务器
        var uploadResponse = await ProductApi().uploadShuntingInfo(
          data: selectedMedia.map((xFile) => File(xFile.path)).toList(),
          code: masItem['code'],
        );

        logger.i('文件上传成功: $uploadResponse');
      }

      // 更新调查内容
      await ProductApi().updateMasInvestigateList({
        'code': masItem['code'],
        'investigateResult': result,
      });

      SmartDialog.dismiss();
      SmartDialog.showToast('保存成功');

      // 刷新数据
      await getMasInvestigate(widget.repairItem);

      // 关闭弹窗
      Navigator.pop(context);
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('保存失败: $e');
      logger.e('保存调查结果失败: $e');
    }
  }
}

// 修程公里数表格组件
class _RepairKilometerTableWidget extends StatefulWidget {
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> repairProcList;
  final VoidCallback? onDataChanged;
  final bool readOnly;

  const _RepairKilometerTableWidget({
    required this.item,
    required this.repairProcList,
    this.onDataChanged,
    this.readOnly = false,
  });

  @override
  _RepairKilometerTableWidgetState createState() =>
      _RepairKilometerTableWidgetState();
}

class _RepairKilometerTableWidgetState
    extends State<_RepairKilometerTableWidget> {
  final logger = AppLogger.logger;

  // 存储修程公里数列表
  List<Map<String, dynamic>> repairProcList = [];

  // TextField controllers - 使用Map来存储每个记录的controller
  Map<String, TextEditingController> kilometerControllers = {};

  @override
  void initState() {
    super.initState();
    _loadRepairProcList();
  }

  // 从item中加载masInvestigateProcList数据（安全解析，避免非 Map 元素导致类型转换报错）
  void _loadRepairProcList() {
    final raw = widget.item['masInvestigateProcList'];
    if (raw != null && raw is List) {
      repairProcList = raw
          .where((e) => e != null && e is Map)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      // 为每个记录创建controller
      for (var i = 0; i < repairProcList.length; i++) {
        final proc = repairProcList[i];
        final code = proc['code']?.toString() ?? '';
        final key = code.isNotEmpty ? code : 'new_$i';
        kilometerControllers[key] = TextEditingController(
          text: proc['repairKilometer']?.toString() ?? '',
        );
      }
    } else {
      repairProcList = [];
      widget.item['masInvestigateProcList'] = [];
    }
  }

  // 新增修程公里数行
  void _addRepairProcRow() {
    setState(() {
      if (widget.item['masInvestigateProcList'] == null) {
        widget.item['masInvestigateProcList'] = [];
      }
      final masInvestigateProcList =
          widget.item['masInvestigateProcList'] as List;
      // 创建新行数据
      final newRow = {
        'code': null, // 新增行没有code
        'masInvestigateCode':
            widget.item['code'] ?? widget.item['encode'] ?? '',
        'repairProcCode': '',
        'repairProcName': '',
        'repairTimes': '',
        'repairTimesCode': '',
        'repairKilometer': null,
        'repairDate': null,
      };

      repairProcList.add(newRow);
      masInvestigateProcList.add(newRow);

      // 为新行创建controller
      final key = 'new_${repairProcList.length - 1}';
      kilometerControllers[key] = TextEditingController();
    });
  }

  // 删除修程公里数行
  void _deleteRepairProcRow(int index) {
    if (index < 0 || index >= repairProcList.length) return;

    setState(() {
      final proc = repairProcList[index];
      final code = proc['code']?.toString() ?? '';
      final key = code.isNotEmpty ? code : 'new_$index';
      kilometerControllers[key]?.dispose();
      kilometerControllers.remove(key);

      repairProcList.removeAt(index);

      final raw = widget.item['masInvestigateProcList'];
      if (raw is List && index < raw.length) {
        raw.removeAt(index);
      }

      // 重新创建controllers（因为索引改变了）
      kilometerControllers.clear();
      for (var i = 0; i < repairProcList.length; i++) {
        final proc = repairProcList[i];
        final code = proc['code']?.toString() ?? '';
        final key = code.isNotEmpty ? code : 'new_$i';
        kilometerControllers[key] = TextEditingController(
          text: proc['repairKilometer']?.toString() ?? '',
        );
      }
    });
  }

  @override
  void dispose() {
    // 释放所有controllers
    for (var controller in kilometerControllers.values) {
      controller.dispose();
    }
    kilometerControllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 格式化日期显示
    String formatDate(String? dateStr) {
      if (dateStr == null || dateStr.isEmpty) return '';
      try {
        DateTime date = DateTime.parse(dateStr);
        return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      } catch (e) {
        return dateStr;
      }
    }

    // 解析日期（仅接受字符串）
    DateTime? parseDate(String? dateStr) {
      if (dateStr == null || dateStr.toString().trim().isEmpty) return null;
      try {
        return DateTime.parse(dateStr);
      } catch (e) {
        return null;
      }
    }

    // 从接口返回值解析日期（可能是 String 或 int 时间戳）
    DateTime? parseDateFromDynamic(dynamic v) {
      if (v == null) return null;
      if (v is String) return parseDate(v);
      if (v is int) {
        try {
          if (v > 10000000000) return DateTime.fromMillisecondsSinceEpoch(v);
          return DateTime.fromMillisecondsSinceEpoch(v * 1000);
        } catch (e) {
          return null;
        }
      }
      return parseDate(v.toString());
    }

    // 将日期转为显示字符串（支持 dynamic 的 repairDate）
    String formatDateDynamic(dynamic dateValue) {
      final dt = parseDateFromDynamic(dateValue);
      if (dt == null) return '';
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }

    // 查询修次列表（repairProcCode）并默认回填第一条；若有多条则由用户点击修次单元格手动选
    Future<void> queryAndFillFirstRepairTimes(
      int index,
      String procCode,
    ) async {
      try {
        final r = await ProductApi().getRepairTimes(
          queryParametrs: {
            'repairProcCode': procCode,
            'pageNum': 0,
            'pageSize': 0,
          },
        );
        final list = r.toMapList();
        if (!mounted) return;
        if (index >= repairProcList.length) return; // 异步期间用户可能删行

        if (list.isEmpty) {
          logger.i('[调查清单-修次查询] repairProcCode=$procCode 返回空');
          SmartDialog.showToast('该修程下暂无修次，请手动填写');
          return;
        }
        // 按 sort 升序排序（sort 为空放最后）
        list.sort((a, b) {
          final sa = a['sort'] is int ? a['sort'] as int : 9999;
          final sb = b['sort'] is int ? b['sort'] as int : 9999;
          return sa.compareTo(sb);
        });
        // 只有 1 条时自动回填第一条
        if (list.length == 1) {
          final first = list.first;
          final timesName = first['name']?.toString() ?? '';
          final timesCode = first['code']?.toString() ?? '';
          logger.i(
              '[调查清单-修次自动回填] proc=$procCode, times=$timesName, code=$timesCode');
          if (!mounted) return;
          if (index >= repairProcList.length) return;
          setState(() {
            repairProcList[index]['repairTimes'] = timesName;
            repairProcList[index]['repairTimesCode'] = timesCode;
            final raw = widget.item['masInvestigateProcList'];
            if (raw is List && index < raw.length) {
              raw[index]['repairTimes'] = timesName;
              raw[index]['repairTimesCode'] = timesCode;
            }
          });
        } else {
          SmartDialog.showToast('该修程下有 ${list.length} 个修次，请点击"修次"单元格手动选择');
        }
      } catch (e, s) {
        logger.e('[调查清单-修次查询失败] repairProcCode=$procCode, error=$e\n$s');
        if (mounted) SmartDialog.showToast('查询修次失败，请稍后再试');
      }
    }

    // 选择修程
    Future<void> selectRepairProc(int index) async {
      if (widget.repairProcList.isEmpty) {
        SmartDialog.showToast('修程列表为空，请稍后再试');
        return;
      }

      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('选择修程'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: widget.repairProcList.length,
              itemBuilder: (context, idx) {
                final proc = widget.repairProcList[idx];
                return ListTile(
                  title: Text(proc['name']?.toString() ??
                      proc['repairProcName']?.toString() ??
                      ''),
                  onTap: () {
                    Navigator.pop(context, proc);
                  },
                );
              },
            ),
          ),
        ),
      );

      if (selected != null && index < repairProcList.length) {
        final procCode = selected['code']?.toString() ?? '';
        final procName = selected['name']?.toString() ??
            selected['repairProcName']?.toString() ??
            '';
        setState(() {
          repairProcList[index]['repairProcCode'] = procCode;
          repairProcList[index]['repairProcName'] = procName;
          // 切换修程时清空旧修次/日期，避免脏数据
          repairProcList[index]['repairTimes'] = '';
          repairProcList[index]['repairTimesCode'] = '';
          repairProcList[index]['repairDate'] = null;
          final raw = widget.item['masInvestigateProcList'];
          if (raw is List && index < raw.length) {
            raw[index]['repairProcCode'] =
                repairProcList[index]['repairProcCode'];
            raw[index]['repairProcName'] =
                repairProcList[index]['repairProcName'];
            raw[index]['repairTimes'] = '';
            raw[index]['repairTimesCode'] = '';
            raw[index]['repairDate'] = null;
          }
        });
        if (procCode.isNotEmpty) {
          await queryAndFillFirstRepairTimes(index, procCode);
        }
      }
    }

    // 手动点击修次单元格弹出选择框
    Future<void> selectRepairTimes(int index) async {
      if (index >= repairProcList.length) return;
      final procCode =
          repairProcList[index]['repairProcCode']?.toString() ?? '';
      if (procCode.isEmpty) {
        SmartDialog.showToast('请先选择修程');
        return;
      }
      SmartDialog.showLoading(msg: '查询修次中...');
      final List<Map<String, dynamic>> list;
      try {
        final r = await ProductApi().getRepairTimes(
          queryParametrs: {
            'repairProcCode': procCode,
            'pageNum': 0,
            'pageSize': 0,
          },
        );
        list = r.toMapList();
        SmartDialog.dismiss(status: SmartStatus.loading);
      } catch (e) {
        SmartDialog.dismiss(status: SmartStatus.loading);
        logger.e('[调查清单-手动查修次失败] repairProcCode=$procCode, error=$e');
        SmartDialog.showToast('查询修次失败');
        return;
      }
      if (!mounted) return;
      if (index >= repairProcList.length) return;
      if (list.isEmpty) {
        SmartDialog.showToast('该修程下暂无修次');
        return;
      }
      list.sort((a, b) {
        final sa = a['sort'] is int ? a['sort'] as int : 9999;
        final sb = b['sort'] is int ? b['sort'] as int : 9999;
        return sa.compareTo(sb);
      });
      final picked = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('选择修次'),
          content: Container(
            width: double.maxFinite,
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (context, idx) {
                final t = list[idx];
                final name =
                    t['name']?.toString() ?? t['code']?.toString() ?? '';
                final remark = t['remark']?.toString() ?? '';
                return ListTile(
                  title: Text(name),
                  subtitle: remark.isEmpty ? null : Text(remark),
                  trailing: Text(t['sort']?.toString() ?? ''),
                  onTap: () => Navigator.pop(context, t),
                );
              },
            ),
          ),
        ),
      );
      if (picked != null && index < repairProcList.length && mounted) {
        final timesName = picked['name']?.toString() ?? '';
        final timesCode = picked['code']?.toString() ?? '';
        setState(() {
          repairProcList[index]['repairTimes'] = timesName;
          repairProcList[index]['repairTimesCode'] = timesCode;
          final raw = widget.item['masInvestigateProcList'];
          if (raw is List && index < raw.length) {
            raw[index]['repairTimes'] = timesName;
            raw[index]['repairTimesCode'] = timesCode;
          }
        });
      }
    }

    // 选择日期
    Future<void> selectDate(int index) async {
      if (index < 0 || index >= repairProcList.length) return;

      final proc = repairProcList[index];
      final currentDate =
          parseDateFromDynamic(proc['repairDate']) ?? DateTime.now();
      final pickedDate = await showDatePicker(
        context: context,
        initialDate: currentDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        helpText: '选择修程日期',
        cancelText: '取消',
        confirmText: '确定',
      );

      if (pickedDate != null) {
        final dateStr =
            '${pickedDate.year}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
        setState(() {
          repairProcList[index]['repairDate'] = dateStr;
          final raw = widget.item['masInvestigateProcList'];
          if (raw is List && index < raw.length) {
            raw[index]['repairDate'] = dateStr;
          }
        });
      }
    }

    // 获取或创建controller
    TextEditingController getKilometerController(int index) {
      if (index >= repairProcList.length) {
        // 如果索引超出范围，创建一个临时controller
        final key = 'temp_$index';
        if (!kilometerControllers.containsKey(key)) {
          kilometerControllers[key] = TextEditingController();
        }
        return kilometerControllers[key]!;
      }

      final proc = repairProcList[index];
      final code = proc['code']?.toString() ?? '';
      final key = code.isNotEmpty ? code : 'new_$index';

      if (!kilometerControllers.containsKey(key)) {
        kilometerControllers[key] = TextEditingController(
          text: proc['repairKilometer']?.toString() ?? '',
        );
      }
      return kilometerControllers[key]!;
    }

    final isReadOnly = widget.readOnly;

    final colWidths = isReadOnly
        ? const {
            0: FlexColumnWidth(1),
            1: FlexColumnWidth(1),
            2: FlexColumnWidth(1),
            3: FlexColumnWidth(1),
          }
        : const {
            0: FlexColumnWidth(1),
            1: FlexColumnWidth(1),
            2: FlexColumnWidth(1),
            3: FlexColumnWidth(1),
            4: FlexColumnWidth(0.5),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Table(
          border: TableBorder.all(),
          columnWidths: colWidths,
          children: [
            // 表头
            TableRow(
              decoration: BoxDecoration(
                color: Colors.grey[300],
              ),
              children: [
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text('修程', textAlign: TextAlign.center),
                ),
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text('修次', textAlign: TextAlign.center),
                ),
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text('走行公里', textAlign: TextAlign.center),
                ),
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text('修程日期', textAlign: TextAlign.center),
                ),
                if (!isReadOnly)
                  const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: Text('操作', textAlign: TextAlign.center),
                  ),
              ],
            ),
            // 动态生成数据行
            ...repairProcList.asMap().entries.map((entry) {
              final index = entry.key;
              final proc = entry.value;

              // 只读显示的单元格
              Widget readonlyCell(String text) {
                return Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
                  ),
                );
              }

              return TableRow(
                children: [
                  // 修程
                  isReadOnly
                      ? readonlyCell(proc['repairProcName']?.toString() ?? '')
                      : Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: InkWell(
                            onTap: () => selectRepairProc(index),
                            child: Container(
                              padding: const EdgeInsets.all(8.0),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.blue),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                proc['repairProcName']?.toString() ?? '点击选择',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.blue),
                              ),
                            ),
                          ),
                        ),
                  // 修次
                  isReadOnly
                      ? readonlyCell(proc['repairTimes']?.toString() ?? '')
                      : Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: InkWell(
                            onTap: () => selectRepairTimes(index),
                            child: Container(
                              padding: const EdgeInsets.all(8.0),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.blue),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                proc['repairTimes']?.toString().isNotEmpty ==
                                        true
                                    ? proc['repairTimes'].toString()
                                    : '点击选择',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.blue),
                              ),
                            ),
                          ),
                        ),
                  // 走行公里
                  isReadOnly
                      ? readonlyCell(proc['repairKilometer']?.toString() ?? '')
                      : Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: TextField(
                            controller: getKilometerController(index),
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                            ),
                            onChanged: (value) {
                              final numValue =
                                  value.isEmpty ? null : double.tryParse(value);
                              repairProcList[index]['repairKilometer'] =
                                  numValue;
                              final raw = widget.item['masInvestigateProcList'];
                              if (raw is List && index < raw.length) {
                                raw[index]['repairKilometer'] = numValue;
                              }
                            },
                          ),
                        ),
                  // 修程日期
                  isReadOnly
                      ? readonlyCell(formatDateDynamic(proc['repairDate']))
                      : Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: InkWell(
                            onTap: () => selectDate(index),
                            child: Container(
                              padding: const EdgeInsets.all(8.0),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.blue),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                formatDateDynamic(proc['repairDate']).isNotEmpty
                                    ? formatDateDynamic(proc['repairDate'])
                                    : '点击选择',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.blue),
                              ),
                            ),
                          ),
                        ),
                  // 删除按钮（仅编辑模式）
                  if (!isReadOnly)
                    Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => _deleteRepairProcRow(index),
                        tooltip: '删除',
                      ),
                    ),
                ],
              );
            }).toList(),
          ],
        ),
        if (!isReadOnly) ...[
          const SizedBox(height: 10),
          // 新增按钮（仅编辑模式）
          ElevatedButton.icon(
            onPressed: _addRepairProcRow,
            icon: const Icon(Icons.add),
            label: const Text('新增修程公里数'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ],
      ],
    );
  }
}

// 调查项卡片组件（带文件上传功能）
class _InvestigateItemCardWidget extends StatefulWidget {
  final Map<String, dynamic> masItem;
  final Function(String result, List<XFile> selectedMedia) onSave;

  const _InvestigateItemCardWidget({
    required this.masItem,
    required this.onSave,
  });

  @override
  _InvestigateItemCardWidgetState createState() =>
      _InvestigateItemCardWidgetState();
}

class _InvestigateItemCardWidgetState
    extends State<_InvestigateItemCardWidget> {
  late TextEditingController resultController;
  final List<XFile> _selectedMedia = [];
  List<String> _uploadedMedia = [];

  /// 仅当调查人为当前用户时可填写
  bool get _isCurrentUserInvestigator {
    final user = Global.profile.permissions?.user;
    if (user == null) return false;
    final itemUserId = widget.masItem['reportUserId']?.toString();
    final itemUserName = widget.masItem['reportUserName']?.toString() ?? '';
    final currentUserId = user.userId?.toString();
    final currentName = user.nickName ?? user.userName ?? '';
    if (currentUserId != null && itemUserId != null && itemUserId.isNotEmpty) {
      return currentUserId == itemUserId;
    }
    return itemUserName.isNotEmpty &&
        currentName.isNotEmpty &&
        itemUserName == currentName;
  }

  @override
  void initState() {
    super.initState();
    resultController = TextEditingController(
      text: widget.masItem['investigateResult'] as String? ?? '',
    );

    // 加载已上传的媒体
    if (widget.masItem['mediaUrls'] != null) {
      _uploadedMedia = List<String>.from(widget.masItem['mediaUrls']);
    }
  }

  @override
  void dispose() {
    resultController.dispose();
    super.dispose();
  }

  // 判断文件是否为视频
  bool _isVideoFile(XFile file) {
    final String path = file.path.toLowerCase();
    return path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.avi') ||
        path.endsWith('.wmv') ||
        path.endsWith('.mkv');
  }

  // 判断URL是否为视频
  bool _isVideoUrl(String url) {
    final String lowerUrl = url.toLowerCase();
    return lowerUrl.contains('.mp4') ||
        lowerUrl.contains('.mov') ||
        lowerUrl.contains('.avi') ||
        lowerUrl.contains('.wmv') ||
        lowerUrl.contains('.mkv');
  }

  // 打开微信风格相机（短按拍照 / 长按录像）
  void _pickMedia() async {
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      maxRecordDuration: const Duration(minutes: 1),
    );
    if (result == null || !mounted) return;
    final XFile file = result['file'];
    setState(() {
      _selectedMedia.add(file);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('排序: ${widget.masItem['sort'] ?? ''}'),
            const SizedBox(height: 4),
            Text('作业项点: ${widget.masItem['investigateTitle'] ?? ''}'),
            const SizedBox(height: 4),
            Text('二级作业项点: ${widget.masItem['investigateContent'] ?? ''}'),
            const SizedBox(height: 4),
            Text('调查部门: ${widget.masItem['deptName'] ?? ''}'),
            const SizedBox(height: 4),
            Text('指派调查班组: ${widget.masItem['teamName'] ?? ''}'),
            const SizedBox(height: 4),
            Text('调查人: ${widget.masItem['reportUserName'] ?? ''}'),
            if (!_isCurrentUserInvestigator)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '仅调查人可填写',
                  style: TextStyle(fontSize: 12, color: Colors.orange.shade700),
                ),
              ),
            const SizedBox(height: 12),
            // 调查结果输入框 - 增加行数（仅调查人可编辑）
            TextField(
              controller: resultController,
              readOnly: !_isCurrentUserInvestigator,
              decoration: InputDecoration(
                labelText: '调查结果',
                border: const OutlineInputBorder(),
                hintText: _isCurrentUserInvestigator ? '请输入调查结果' : '仅调查人可填写',
              ),
              maxLines: 10,
              minLines: 5,
            ),
            const SizedBox(height: 16),
            // 上传附件区域（仅调查人可见）
            if (_isCurrentUserInvestigator) ...[
              const Text(
                '上传附件',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              // 显示已上传的媒体
              if (_uploadedMedia.isNotEmpty) ...[
                const Text('已上传附件:', style: TextStyle(fontSize: 14)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 120,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _uploadedMedia.length,
                    itemBuilder: (context, index) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Stack(
                          children: [
                            GestureDetector(
                              onTap: () {
                                // 预览已上传的媒体
                                _previewUploadedMedia(_uploadedMedia[index]);
                              },
                              child: Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: _isVideoUrl(_uploadedMedia[index])
                                    ? const Icon(Icons.video_library,
                                        size: 60, color: Colors.blue)
                                    : Image.network(
                                        _uploadedMedia[index],
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (context, error, stackTrace) {
                                          return const Icon(Icons.error);
                                        },
                                      ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 15),
              ],
              // 显示新选择的媒体
              if (_selectedMedia.isNotEmpty) ...[
                const Text('待上传附件:', style: TextStyle(fontSize: 14)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 120,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _selectedMedia.length,
                    itemBuilder: (context, index) {
                      final media = _selectedMedia[index];
                      final isVideo = _isVideoFile(media);

                      return Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Stack(
                          children: [
                            GestureDetector(
                              onTap: () {
                                // 预览选择的媒体
                                _previewSelectedMedia(media);
                              },
                              child: Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: isVideo
                                    ? const Icon(Icons.videocam,
                                        size: 60, color: Colors.blue)
                                    : FutureBuilder<Uint8List?>(
                                        future: media.readAsBytes(),
                                        builder: (context, snapshot) {
                                          if (snapshot.connectionState ==
                                                  ConnectionState.done &&
                                              snapshot.hasData) {
                                            return Image.memory(
                                              snapshot.data!,
                                              fit: BoxFit.cover,
                                            );
                                          } else {
                                            return const Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            );
                                          }
                                        },
                                      ),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedMedia.removeAt(index);
                                  });
                                },
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  color: Colors.red.withOpacity(0.8),
                                  child: const Icon(
                                    Icons.close,
                                    size: 22,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 15),
              ],
              // 添加媒体按钮（短按拍照 / 长按录像）
              SizedBox(
                height: 40,
                child: ElevatedButton.icon(
                  onPressed: _pickMedia,
                  icon: const Icon(Icons.photo_camera, size: 18),
                  label: const Text('拍照/录像', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () async {
                    await widget.onSave(resultController.text, _selectedMedia);
                  },
                  child: const Text('保存'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // 预览已上传的媒体
  void _previewUploadedMedia(String mediaUrl) {
    if (_isVideoUrl(mediaUrl)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => _VideoPreviewPage(videoUrl: mediaUrl),
        ),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => _ImagePreviewPage(imageUrl: mediaUrl),
        ),
      );
    }
  }

  // 预览已选择的媒体
  void _previewSelectedMedia(XFile media) {
    if (_isVideoFile(media)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => _VideoPreviewPage(videoFile: media),
        ),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => _ImagePreviewPage(imageFile: media),
        ),
      );
    }
  }
}

// 图片预览页面
class _ImagePreviewPage extends StatelessWidget {
  final String? imageUrl;
  final XFile? imageFile;

  const _ImagePreviewPage({this.imageUrl, this.imageFile});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('图片预览'),
        backgroundColor: Colors.black,
      ),
      backgroundColor: Colors.black,
      body: Center(
        child: imageUrl != null
            ? Image.network(imageUrl!)
            : imageFile != null
                ? FutureBuilder<Uint8List?>(
                    future: imageFile!.readAsBytes(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.done &&
                          snapshot.hasData) {
                        return Image.memory(snapshot.data!);
                      } else {
                        return const CircularProgressIndicator();
                      }
                    },
                  )
                : const Icon(Icons.error),
      ),
    );
  }
}

// 视频预览页面
class _VideoPreviewPage extends StatefulWidget {
  final String? videoUrl;
  final XFile? videoFile;

  const _VideoPreviewPage({this.videoUrl, this.videoFile});

  @override
  _VideoPreviewPageState createState() => _VideoPreviewPageState();
}

class _VideoPreviewPageState extends State<_VideoPreviewPage> {
  late VideoPlayerController _controller;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();

    if (widget.videoUrl != null) {
      _controller = VideoPlayerController.network(widget.videoUrl!);
    } else if (widget.videoFile != null) {
      _controller = VideoPlayerController.file(File(widget.videoFile!.path));
    }

    _controller.initialize().then((_) {
      setState(() {
        _initialized = true;
      });
      _controller.play();
    }).catchError((error) {
      SmartDialog.showToast('视频加载失败: $error');
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('视频预览'),
        backgroundColor: Colors.black,
      ),
      backgroundColor: Colors.black,
      body: Center(
        child: _initialized
            ? AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: VideoPlayer(_controller),
              )
            : const CircularProgressIndicator(),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          setState(() {
            _controller.value.isPlaying
                ? _controller.pause()
                : _controller.play();
          });
        },
        child: Icon(
          _controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
        ),
      ),
    );
  }
}

// ============ 派工弹窗组件 ============
class _DispatchDialog extends StatefulWidget {
  final Map<String, dynamic> investigateItem;
  final VoidCallback onSaved;

  const _DispatchDialog({
    required this.investigateItem,
    required this.onSaved,
  });

  @override
  State<_DispatchDialog> createState() => _DispatchDialogState();
}

class _DispatchDialogState extends State<_DispatchDialog> {
  final _logger = AppLogger.logger;

  bool _loadingDept = true;
  bool _loadingUsers = false;
  List _deptTree = [];
  List _currentUsers = [];

  // 当前选中的部门（从树中一层层点进去）
  Map<String, dynamic>? _selectedDept;
  // 当前面包屑路径，用于显示"上级部门 > 子部门"
  final List<Map<String, dynamic>> _deptPath = [];
  // 派工到哪个调查项点
  List<Map<String, dynamic>> _investigateSubItems = [];
  Map<String, dynamic>? _selectedSubItem;
  // 选中的调查人
  Map<String, dynamic>? _selectedUser;

  @override
  void initState() {
    super.initState();
    _parseInvestigateSubItems();
    _loadDeptTree();
  }

  /// 解析调查清单里的子项（masInvestigateListList），
  /// 派工是针对具体的"调查项点"（masInvestigateListList 中的每一条）进行的。
  void _parseInvestigateSubItems() {
    final raw = widget.investigateItem['masInvestigateListList'] ?? [];
    if (raw is List) {
      _investigateSubItems = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    // 默认选第一条
    if (_investigateSubItems.isNotEmpty) {
      _selectedSubItem = _investigateSubItems.first;
      // 预填已有派工信息
      final existingUserId = _selectedSubItem!['reportUserId']?.toString();
      final existingUserName = _selectedSubItem!['reportUserName']?.toString();
      if (existingUserId != null && existingUserId.isNotEmpty) {
        _selectedUser = {
          'userId': _selectedSubItem!['reportUserId'],
          'nickName': existingUserName,
          'userName': existingUserName,
        };
      }
    }
  }

  Future<void> _loadDeptTree() async {
    try {
      final r = await JtApi().getUserDeptree();
      List tree = [];
      if (r != null && r.isNotEmpty && r is List) {
        final first = r[0];
        if (first is Map && first['children'] is List) {
          final level1 = (first['children'] as List);
          // 取第一个一级部门下的 children（车间/班组层级）
          if (level1.isNotEmpty &&
              level1.first is Map &&
              level1.first['children'] is List) {
            tree = level1.first['children'] as List;
          } else {
            tree = level1;
          }
        } else {
          tree = r;
        }
      }
      if (!mounted) return;
      setState(() {
        _deptTree = tree;
        _loadingDept = false;
      });
    } catch (e) {
      _logger.e('派工弹窗-获取部门树失败: $e');
      if (!mounted) return;
      setState(() => _loadingDept = false);
      showToast('获取部门班组失败');
    }
  }

  Future<void> _loadUsersByDept(Map<String, dynamic> dept) async {
    final deptId = dept['id'] ?? dept['deptId'] ?? dept['code'];
    if (deptId == null) {
      showToast('该部门无可用人员');
      return;
    }
    setState(() {
      _loadingUsers = true;
      _selectedUser = null;
    });
    try {
      final r = await JtApi().getUserList(
        queryParametrs: {'pageNum': 0, 'pageSize': 0, 'deptId': deptId},
      );
      List users = [];
      if (r != null && r is Map) {
        users = r['rows'] ?? r['data'] ?? [];
      } else if (r is List) {
        users = r;
      }
      if (!mounted) return;
      setState(() {
        _currentUsers = users
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loadingUsers = false;
      });
    } catch (e) {
      _logger.e('派工弹窗-获取人员失败: $e');
      if (!mounted) return;
      setState(() => _loadingUsers = false);
      showToast('获取人员失败');
    }
  }

  /// 点击部门节点：如果有 children 就进入下一层；
  /// 否则视为"班组"，加载该班组人员
  Future<void> _onTapDept(Map<String, dynamic> dept) async {
    _deptPath.add(dept);
    final children = dept['children'];
    if (children != null && children is List && children.isNotEmpty) {
      setState(() {
        _selectedDept = dept;
        _deptTree = children;
        _currentUsers = [];
        _selectedUser = null;
      });
    } else {
      // 叶子部门，加载人员
      setState(() => _selectedDept = dept);
      await _loadUsersByDept(dept);
    }
  }

  /// 面包屑返回上一级
  void _goBackDept() {
    if (_deptPath.isEmpty) return;
    _deptPath.removeLast();
    if (_deptPath.isEmpty) {
      // 回到最初
      _loadDeptTree();
      return;
    }
    // 从根开始重建 path 对应的 children
    try {
      // 重新从头加载并逐级下钻
      _loadDeptTree().then((_) {
        if (!mounted) return;
        List current = _deptTree;
        Map<String, dynamic>? last;
        for (final d in _deptPath) {
          final found = current.whereType<Map>().firstWhere(
                (e) =>
                    (e['id']?.toString() == d['id']?.toString()) ||
                    (e['name']?.toString() == d['name']?.toString()),
                orElse: () => <String, dynamic>{},
              );
          if ((found as Map).isEmpty) break;
          last = Map<String, dynamic>.from(found);
          final c = found['children'];
          if (c is List && c.isNotEmpty) {
            current = c;
          } else {
            current = [];
          }
        }
        setState(() {
          _deptTree = current;
          _selectedDept = last;
          _currentUsers = [];
          _selectedUser = null;
        });
      });
    } catch (_) {}
  }

  Future<void> _onConfirm() async {
    if (_selectedSubItem == null) {
      showToast('请选择调查项点');
      return;
    }
    if (_selectedUser == null) {
      showToast('请选择调查人');
      return;
    }
    SmartDialog.showLoading(msg: '正在保存派工...');
    try {
      final deptId = _selectedDept?['id'] ?? _selectedDept?['deptId'];
      final deptName =
          _selectedDept?['name'] ?? _selectedDept?['deptName'] ?? '';
      final userId = _selectedUser!['userId'] ?? _selectedUser!['id'];
      final userName = _selectedUser!['nickName'] ??
          _selectedUser!['userName'] ??
          _selectedUser!['name'] ??
          '';

      // 更新调查项点的派工信息
      final subItemCode = _selectedSubItem!['code'];
      await ProductApi().updateMasInvestigateList({
        'code': subItemCode,
        'deptId': deptId,
        'deptName': deptName,
        'teamId': deptId,
        'teamName': deptName,
        'reportUserId': userId,
        'reportUserName': userName,
      });

      SmartDialog.dismiss();
      widget.onSaved();
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('派工保存失败: $e');
      showToast('派工保存失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('调查清单派工'),
      content: SizedBox(
        width: double.maxFinite,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ===== 1. 选择调查项点 =====
            const Text('选择调查项点', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(6),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<Map<String, dynamic>>(
                  value: _selectedSubItem,
                  isExpanded: true,
                  items: _investigateSubItems.map((e) {
                    final title = e['investigateTitle'] ?? '';
                    final content = e['investigateContent'] ?? '';
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: e,
                      child: Text(
                        '$title${content.isNotEmpty ? ' - $content' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedSubItem = v;
                      // 预填已有派工
                      if (v != null) {
                        final uid = v['reportUserId']?.toString();
                        final uname = v['reportUserName']?.toString();
                        if (uid != null && uid.isNotEmpty) {
                          _selectedUser = {
                            'userId': v['reportUserId'],
                            'nickName': uname,
                            'userName': uname,
                          };
                        } else {
                          _selectedUser = null;
                        }
                      }
                    });
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ===== 2. 部门面包屑 =====
            if (_deptPath.isNotEmpty) ...[
              GestureDetector(
                onTap: _goBackDept,
                child: Row(
                  children: [
                    const Icon(Icons.arrow_back, size: 16, color: Colors.blue),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _deptPath.map((e) => e['name'] ?? '').join(' > '),
                        style:
                            const TextStyle(color: Colors.blue, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // ===== 3. 部门列表 =====
            const Text('选择班组/部门',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Expanded(
              child: _loadingDept
                  ? const Center(child: CircularProgressIndicator())
                  : _deptTree.isEmpty
                      ? const Center(child: Text('暂无可选部门'))
                      : ListView.builder(
                          itemCount: _deptTree.length,
                          itemBuilder: (context, idx) {
                            final dept = _deptTree[idx];
                            final name =
                                dept['name'] ?? dept['deptName'] ?? '(未命名)';
                            final hasChildren = dept['children'] is List &&
                                (dept['children'] as List).isNotEmpty;
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                hasChildren ? Icons.folder : Icons.group,
                                color: hasChildren ? Colors.amber : Colors.blue,
                              ),
                              title: Text(name.toString()),
                              trailing: Icon(
                                hasChildren
                                    ? Icons.chevron_right
                                    : Icons.people,
                                size: 18,
                              ),
                              onTap: () => _onTapDept(dept),
                            );
                          },
                        ),
            ),
            const SizedBox(height: 8),

            // ===== 4. 人员列表 =====
            const Text('选择调查人', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            SizedBox(
              height: 120,
              child: _loadingUsers
                  ? const Center(child: CircularProgressIndicator())
                  : _currentUsers.isEmpty
                      ? const Center(
                          child: Text('请先选择一个班组',
                              style: TextStyle(color: Colors.grey)))
                      : ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: _currentUsers.length,
                          itemBuilder: (context, idx) {
                            final u = _currentUsers[idx];
                            final userId = u['userId'] ?? u['id'];
                            final name = u['nickName'] ??
                                u['userName'] ??
                                u['name'] ??
                                '';
                            final selected = _selectedUser != null &&
                                (_selectedUser!['userId']?.toString() ==
                                        userId?.toString() ||
                                    _selectedUser!['id']?.toString() ==
                                        userId?.toString());
                            return GestureDetector(
                              onTap: () {
                                setState(() => _selectedUser = u);
                              },
                              child: Container(
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.blue.shade100
                                      : Colors.grey.shade100,
                                  border: Border.all(
                                    color: selected
                                        ? Colors.blue
                                        : Colors.transparent,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    CircleAvatar(
                                      radius: 18,
                                      child: Text(
                                        name.isNotEmpty
                                            ? name.toString().substring(0, 1)
                                            : '?',
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      name.toString(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: selected
                                            ? Colors.blue
                                            : Colors.black87,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: _onConfirm,
          child: const Text('确定派工'),
        ),
      ],
    );
  }
}

/// 调查清单填报完整页面（Scaffold），基本信息与"查看"弹窗一致，
/// 修程公里数可编辑，底部保存按钮。
class _InvestigateEditPage extends StatefulWidget {
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> repairProcList;
  final VoidCallback onSaved;
  const _InvestigateEditPage({
    required this.item,
    required this.repairProcList,
    required this.onSaved,
  });

  @override
  State<_InvestigateEditPage> createState() => _InvestigateEditPageState();
}

class _InvestigateEditPageState extends State<_InvestigateEditPage> {
  final _logger = AppLogger.logger;
  bool _saving = false;

  String pick(dynamic v, [String fallback = '']) {
    if (v == null) return fallback;
    final s = v.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Widget sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A))),
        ],
      ),
    );
  }

  Widget fieldCell(String label, dynamic value, {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          const SizedBox(height: 2),
          Text(pick(value),
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: valueColor ?? const Color(0xFF0F172A))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final titleText =
        '${pick(item['typeName'])}-${pick(item['trainNum'])}-调查清单';

    final masInvestigateListRaw = item['masInvestigateListList'] ?? [];
    List<Map<String, dynamic>> subItems = [];
    if (masInvestigateListRaw is List) {
      subItems = masInvestigateListRaw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('调查清单填报'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ===== 顶部标题 =====
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titleText,
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF065F46))),
                        const SizedBox(height: 4),
                        Text('通知单号: ${pick(item['encode'])}',
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF64748B))),
                      ],
                    ),
                  ),

                  // ===== 1. 基本信息 =====
                  sectionHeader('基本信息'),
                  // 故障现象（整行）
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('故障现象',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF64748B))),
                        const SizedBox(height: 4),
                        Text(pick(item['faultInformation']),
                            style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF0F172A),
                                height: 1.4)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // 三列网格
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 0,
                    crossAxisSpacing: 0,
                    childAspectRatio: 3 / 1.4,
                    children: [
                      fieldCell('故障类别', item['failureCategory']),
                      fieldCell('故障时间', item['faultDate']),
                      fieldCell('停留地点', item['trainLocation']),
                      fieldCell('机型', item['typeName']),
                      fieldCell('车号', item['trainNum']),
                      fieldCell('填报人', item['reportUserName']),
                    ],
                  ),

                  // ===== 2. 修程公里数（可编辑） =====
                  sectionHeader('修程公里数'),
                  _RepairKilometerTableWidget(
                    item: item,
                    repairProcList: widget.repairProcList,
                    readOnly: false,
                    onDataChanged: () {},
                  ),

                  // ===== 3. 调查部门/班组/人 =====
                  sectionHeader('调查信息'),
                  Row(
                    children: [
                      Expanded(
                          child: fieldCell(
                              '调查部门', pick(item['repairProcDeptName']))),
                      Expanded(
                          child:
                              fieldCell('调查班组', pick(item['repairProcName']))),
                      Expanded(
                          child:
                              fieldCell('调查人', pick(item['reportUserName']))),
                    ],
                  ),

                  // ===== 4. 作业项列表 =====
                  sectionHeader('作业项列表'),
                  if (subItems.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Center(
                        child: Text('暂无调查内容',
                            style: TextStyle(color: Colors.grey, fontSize: 13)),
                      ),
                    )
                  else
                    ...subItems.map((masItem) => _InvestigateItemCardWidget(
                          masItem: masItem,
                          onSave: (result, media) {
                            _logger.i(
                                '作业项保存: result=$result, mediaCount=${media.length}');
                          },
                        )),
                ],
              ),
            ),
          ),

          // ===== 底部保存按钮 =====
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _onSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save, size: 20),
                  label: Text(_saving ? '保存中...' : '保存'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onSave() async {
    setState(() => _saving = true);
    try {
      final item = widget.item;
      final mainCode = item['code'] ?? item['encode'];
      if (mainCode == null || mainCode.toString().trim().isEmpty) {
        if (!mounted) return;
        showToast('调查单编号缺失');
        return;
      }

      final rawList = item['masInvestigateProcList'];
      if (rawList == null || rawList is! List) {
        if (!mounted) return;
        showToast('没有可保存的修程公里数');
        return;
      }

      List<Map<String, dynamic>> procListToSave = [];
      for (var proc in rawList) {
        if (proc == null || proc is! Map) continue;
        Map<String, dynamic> procMap = Map<String, dynamic>.from(proc);
        Map<String, dynamic> cleanProc = {
          'masInvestigateCode':
              procMap['masInvestigateCode'] ?? mainCode.toString(),
        };
        if (procMap['code'] != null) cleanProc['code'] = procMap['code'];
        if (procMap['repairProcCode'] != null &&
            procMap['repairProcCode'].toString().trim().isNotEmpty) {
          cleanProc['repairProcCode'] = procMap['repairProcCode'];
        }
        if (procMap['repairProcName'] != null &&
            procMap['repairProcName'].toString().trim().isNotEmpty) {
          cleanProc['repairProcName'] = procMap['repairProcName'];
        }
        if (procMap['repairTimes'] != null &&
            procMap['repairTimes'].toString().trim().isNotEmpty) {
          cleanProc['repairTimes'] = procMap['repairTimes'];
        }
        if (procMap['repairTimesCode'] != null &&
            procMap['repairTimesCode'].toString().trim().isNotEmpty) {
          cleanProc['repairTimesCode'] = procMap['repairTimesCode'];
        }
        if (procMap['repairKilometer'] != null) {
          cleanProc['repairKilometer'] = procMap['repairKilometer'];
        }
        if (procMap['repairDate'] != null &&
            procMap['repairDate'].toString().trim().isNotEmpty) {
          cleanProc['repairDate'] = procMap['repairDate'];
        }
        procListToSave.add(cleanProc);
      }

      Map<String, dynamic> saveData = {
        'code': mainCode,
        'masInvestigateProcList': procListToSave,
        'encode': item['encode'],
        'trainEntryCode': item['trainEntryCode'],
        'masInvestigateListList': item['masInvestigateListList'],
      };

      _logger.i('保存调查清单数据: $saveData');
      await ProductApi().updateMasInvestigateList(saveData);

      if (!mounted) return;
      showToast('保存成功');
      widget.onSaved();
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      showToast('保存失败: $e');
      _logger.e('保存调查清单失败: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
