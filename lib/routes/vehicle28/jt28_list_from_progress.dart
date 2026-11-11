import 'package:jcjx_phone/index.dart';

/// 从作业进度页跳转过来的机统28专检列表
class Jt28ListFromProgress extends StatefulWidget {
  /// 接口筛选参数
  final String deptName;
  final String? trainType;
  final String processMainNode;
  final String? repairProcCode;
  final String? trainEntryCode;
  final String? machineModel;

  const Jt28ListFromProgress({
    super.key,
    required this.deptName,
    this.trainType,
    required this.processMainNode,
    this.repairProcCode,
    this.trainEntryCode,
    this.machineModel,
  });

  @override
  State<Jt28ListFromProgress> createState() => _Jt28ListFromProgressState();
}

class _Jt28ListFromProgressState extends State<Jt28ListFromProgress> {
  final logger = AppLogger.logger;
  final _items = <JtMessage>[];
  bool _hasMore = true;
  bool _isLoading = true;
  int _pageNum = 1;

  @override
  void initState() {
    super.initState();
    _queryData();
  }

  Future<void> _queryData() async {
    if (!_hasMore && _items.isNotEmpty) return;
    try {
      setState(() => _isLoading = _pageNum == 1);
      // 完全对齐 jt28_search.dart：pageNum/pageSize 放 queryParameters，body 不含 repairProcCode/processMainNode
      final userDeptId = Global.profile.permissions?.user.dept?.parentId;
      final userDeptName = Global.profile.permissions?.user.dept?.parentName;
      final queryParameters = {'pageNum': _pageNum, 'pageSize': 10};
      final body = {
        'code': null,
        'trainType': widget.trainType ?? '',
        'machineModel': widget.machineModel ?? '',
        'faultyComponent': '',
        'queryConfigCodeList': [],
        'queryRoleId': null,
        'queryStartTime': null,
        'queryEndTime': null,
        'repairPerson': null,
        'trainEntryCode': widget.trainEntryCode ?? '',
        'deptId': userDeptId,
        'deptName': userDeptName,
      };
      logger.i('[机统28-作业进度][Query] $queryParameters');
      logger.i('[机统28-作业进度][Body] $body');
      final r = await ProductApi().selectRepairSys28ByConfigCodeList(
        queryParametrs: queryParameters,
        data: body,
      );
      // 兼容返回结构 r.data.data.rows
      List<dynamic> rows = [];
      if (r is Map) {
        final inner = r['data'];
        if (inner is Map) {
          final inner2 = inner['data'];
          if (inner2 is Map) {
            rows = inner2['rows'] ?? [];
          } else if (inner2 is List) {
            rows = inner2;
          }
        }
      }
      logger.i('[机统28-作业进度][返回] rows=${rows.length}');
      setState(() {
        if (_pageNum == 1) {
          _items
            ..clear()
            ..addAll(rows.map((e) => JtMessage.fromJson(e as Map<String, dynamic>)));
        } else {
          _items.addAll(rows.map((e) => JtMessage.fromJson(e as Map<String, dynamic>)));
        }
        _hasMore = rows.isNotEmpty && rows.length % 10 == 0;
        _pageNum++;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.deptName} · ${widget.processMainNode} · 机统28'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      backgroundColor: const Color(0xFFF4F6FA),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              '暂无机统28数据',
              style: TextStyle(fontSize: 15, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollEndNotification &&
            n.metrics.extentAfter == 0 &&
            _hasMore) {
          _queryData();
        }
        return false;
      },
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == _items.length) {
            return Container(
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return _itemWidget(_items[index]);
        },
      ),
    );
  }

  Widget _itemWidget(JtMessage item) {
    String safe(String? v, {String d = ''}) =>
        (v == null || v.isEmpty) ? d : v;

    final hasMedia = item.repairPicture != null && item.repairPicture!.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.blue.shade300),
        borderRadius: BorderRadius.circular(8.0),
        color: Colors.white,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部：机型-车号 + 状态
          Row(
            children: [
              Expanded(
                child: Text(
                  '${item.trainType ?? ''}-${item.trainNum ?? ''}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _buildStatusBadge(item.completeStatus ?? item.status),
            ],
          ),
          const SizedBox(height: 8),
          // 故障现象 + 建议施修方案 + 施修方案
          _buildInfoRow([
            _buildInfoItem('故障现象', safe(item.faultDescription)),
            _buildInfoItem('建议施修方案', safe(item.repairScheme)),
          ]),
          const SizedBox(height: 8),
          _buildInfoRow([
            _buildInfoItem('施修方案', safe(item.maintenanceNotice)),
          ]),
          const SizedBox(height: 8),
          // 查看媒体按钮
          if (hasMedia)
            Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    PhotoPreviewDialog.show(
                      context,
                      item.repairPicture ?? '',
                      ProductApi().getFaultVideoAndImage,
                    );
                  },
                  icon: const Icon(Icons.photo_library, size: 18),
                  label: const Text('查看故障视频及图片'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ),
          // 提报信息
          _buildInfoRow([
            _buildInfoItem('提报人', safe(item.reporterName)),
            _buildInfoItem('提报时间', safe(item.reportDate)),
            _buildInfoItem('部门', safe(item.deptName)),
          ]),
          const SizedBox(height: 8),
          // 班组信息
          _buildInfoRow([
            _buildInfoItem('主修', safe(item.repairName)),
            _buildInfoItem('辅修', safe(item.assistantName)),
            _buildInfoItem('检修作业来源', safe(item.repairResourceName)),
          ]),
          const SizedBox(height: 8),
          // 专检 + 互检
          Row(
            children: [
              Expanded(child: _buildInfoItem('专检', safe(item.specialName))),
              Expanded(child: _buildInfoItem('互检', safe(item.mutualName))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(List<Widget> children) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children.map((c) => Expanded(child: c)).toList(),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label:',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(int? code) {
    if (code == null) return const SizedBox.shrink();
    const map = {
      0: ('待施修', Color(0xFFFF9800)),
      1: ('待派工', Colors.blueAccent),
      2: ('待互检', Color(0xFF9C27B0)),
      3: ('待专检', Colors.indigoAccent),
      4: ('已完成', Color(0xFF10B981)),
      5: ('已放行', Color(0xFF607D8B)),
      6: ('已开工', Color(0xFF2563EB)),
    };
    final info = map[code];
    if (info == null) return const SizedBox.shrink();
    final (text, bg) = info;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg.withOpacity(0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: bg),
      ),
    );
  }
}
