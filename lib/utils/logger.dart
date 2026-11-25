// lib/utils/logger.dart
import 'package:logger/logger.dart';

class AppLogger {
  static final Logger _logger = Logger(
    // release 构建同样输出日志，否则线上问题无任何日志可查
    filter: ProductionFilter(),
    printer: PrettyPrinter(), // 漂亮的日志格式化
  );

  static Logger get logger => _logger;
}