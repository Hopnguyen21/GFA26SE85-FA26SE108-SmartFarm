import 'package:flutter/services.dart' show PlatformException;

/// Mã lỗi của camera/thư viện ảnh → câu hướng dẫn người dùng làm gì tiếp.
const _photoPickerMessages = <String, String>{
  'camera_access_denied': _cameraDenied,
  'camera_access_denied_without_prompt': _cameraDenied,
  'camera_access_restricted': _cameraDenied,
  'photo_access_denied': _photoDenied,
  'photo_access_restricted': _photoDenied,
  'no_available_camera':
      'Máy không có camera dùng được. Hãy chọn ảnh từ thư viện.',
  'already_active':
      'Camera hoặc thư viện ảnh đang mở. Hãy hoàn tất hoặc đóng cửa sổ đó rồi thử lại.',
};
const _cameraDenied =
    'Ứng dụng chưa được phép dùng camera. Hãy bật quyền Camera cho SmartFarm trong Cài đặt của máy rồi thử lại.';
const _photoDenied =
    'Ứng dụng chưa được phép xem ảnh. Hãy bật quyền Ảnh cho SmartFarm trong Cài đặt của máy rồi thử lại.';

/// Chữ lỗi cho người dùng. Lỗi kỹ thuật của Dart (kiểu dữ liệu, định dạng, thiếu thành phần) KHÔNG được hiện nguyên văn
/// (kiểu như "type List is not a subtype of type Map"): nói rõ là dữ liệu máy chủ trả về sai định dạng.
/// Lỗi mạng / socket / backend tiếng Anh được dịch 100% sang tiếng Việt dễ hiểu.
String userFacingError(Object error) {
  if (error is PlatformException) {
    final message = _photoPickerMessages[error.code];
    if (message != null) return message;
  }
  if (error is TypeError ||
      error is FormatException ||
      error is NoSuchMethodError) {
    return 'Dữ liệu máy chủ trả về không đúng định dạng. Hãy thử lại sau; nếu vẫn lỗi, báo quản trị viên.';
  }
  final msg = error.toString().replaceFirst('Exception: ', '').trim();
  final low = msg.toLowerCase();
  if (low == 'an unexpected error occurred' ||
      low == 'an unexpected error occurred.') {
    return 'Máy chủ gặp lỗi. Vui lòng thử lại.';
  }

  // 1. Lỗi tài khoản & xác thực
  if (low.contains('the account is temporarily locked')) {
    return 'Tài khoản đã bị tạm khóa do nhập sai mật khẩu nhiều lần. Vui lòng thử lại sau 15 phút hoặc liên hệ quản trị viên.';
  }
  if (low.contains('the account is not active')) {
    return 'Tài khoản hiện đang bị khóa hoặc chưa được kích hoạt.';
  }
  if (low.contains('invalid email or password')) {
    return 'Email hoặc mật khẩu không chính xác.';
  }
  if (low.contains('password must be 8-100 characters')) {
    return 'Mật khẩu phải dài 8–100 ký tự và bao gồm chữ hoa, chữ thường, chữ số và ký tự đặc biệt.';
  }
  if (low.contains('current password is incorrect')) {
    return 'Mật khẩu hiện tại không chính xác.';
  }
  if (low.contains('an account with this email already exists')) {
    return 'Email này đã được sử dụng cho một tài khoản khác. Vui lòng đăng nhập hoặc dùng email khác.';
  }
  if (low.contains('public registration allows only')) {
    return 'Đăng ký công khai chỉ áp dụng cho Chủ trang trại hoặc Nông dân.';
  }

  // 2. Lỗi mạng, kết nối & socket (đặc biệt khi chạy môi trường dev/local hoặc mất mạng)
  if (low.contains('connection refused') ||
      low.contains('errno = 111') ||
      low.contains('socketexception: os error: connection refused')) {
    return 'Hiện chưa kết nối được với hệ thống SmartFarm. Vui lòng kiểm tra Wi-Fi/4G hoặc thử lại sau ít phút.';
  }
  if (low.contains('failed host lookup') ||
      low.contains('no address associated with hostname')) {
    return 'Không thể kết nối đến hệ thống. Vui lòng kiểm tra lại kết nối mạng Wi-Fi/4G rồi thử lại.';
  }
  if (low.contains('network is unreachable') ||
      low.contains('network_unreachable')) {
    return 'Mạng không khả dụng. Vui lòng kiểm tra kết nối Wi-Fi hoặc 4G/5G của điện thoại.';
  }
  if (low.contains('connection reset by peer') ||
      low.contains('connection was aborted') ||
      low.contains('software in your host machine')) {
    return 'Kết nối bị gián đoạn giữa chừng. Vui lòng kiểm tra mạng và thử lại.';
  }
  if (low.contains('timed out') ||
      low.contains('timeout') ||
      low.contains('deadline exceeded')) {
    return 'Kết nối đang chậm, quá thời gian chờ. Vui lòng kiểm tra mạng và thử lại.';
  }
  if (low.contains('chưa nhận được handshake từ gateway') ||
      low.contains('gateway bootstrap handshake') ||
      low.contains('gateway mqtt/bootstrap handshake')) {
    return 'Chưa nhận được tín hiệu phản hồi từ Trạm thu phát. Vui lòng kiểm tra nguồn điện và mạng Wi-Fi của thiết bị rồi thử lại.';
  }
  if (low.contains('handshake') || low.contains('certificate')) {
    return 'Kết nối bảo mật chưa ổn định. Vui lòng kiểm tra ngày giờ trên điện thoại hoặc thử lại sau ít phút.';
  }

  // 3. Lỗi quyền & phiên làm việc
  if (low == 'unauthorized' || low == 'token expired') {
    return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  }
  if (low == 'forbidden') {
    return 'Bạn không có quyền thực hiện thao tác này.';
  }
  if (!low.contains('was not found') &&
      (low == 'not found' ||
          low == '404' ||
          low == 'http 404' ||
          low == '404 not found')) {
    return 'Không tìm thấy tài nguyên hoặc dịch vụ yêu cầu.';
  }
  if (low == 'internal server error' || low == '500') {
    return 'Máy chủ đang gặp sự cố nội bộ. Vui lòng thử lại sau.';
  }
  if (low == 'bad gateway' || low == '502') {
    return 'Hệ thống đang tạm thời gián đoạn. Vui lòng thử lại sau ít phút.';
  }
  if (low == 'service unavailable' || low == '503') {
    return 'Hệ thống đang bảo trì tạm thời. Vui lòng quay lại sau ít phút.';
  }

  // 4. Lỗi nghiệp vụ IoT & Triển khai
  if (low.contains('only the assigned technician')) {
    return 'Phiếu dịch vụ này chưa được gán cho bạn. Hãy nhờ quản trị viên gán phiếu cho bạn.';
  }
  if (low.contains('plan items must be non-empty')) {
    return 'Kế hoạch thiết bị đang trống: cần ít nhất một model thiết bị hợp lệ.';
  }
  if (low.contains('device model is not in the confirmed deployment plan')) {
    return 'Thiết bị không thuộc model nào trong kế hoạch đã xác nhận.';
  }
  if (low.contains('deposit must be paid before')) {
    return 'Cần ký hợp đồng và thanh toán tạm ứng trước bước này.';
  }
  if (low.contains('zone already has a non-terminal deployment request')) {
    return 'Khu vực này đang có một yêu cầu lắp đặt chưa hoàn tất.';
  }
  if (low.contains('an operating zone cannot change area or boundary')) {
    return 'Khu vực đang canh tác nên không thể thay đổi ranh giới hoặc diện tích.';
  }

  // 5. Lỗi thanh toán trực tuyến & PayOS / VietQR
  if (low.contains('cổng thanh toán payos chưa được cấu hình') ||
      low.contains('payos configuration is missing')) {
    return 'Cổng thanh toán PayOS chưa được cấu hình trên hệ thống. Quản trị viên vui lòng kiểm tra thiết lập PayOS.';
  }
  if (low.contains('hóa đơn đã có giao dịch payos đang chờ xử lý') ||
      low.contains('bill already has a pending payos transaction')) {
    return 'Hóa đơn đã có giao dịch PayOS đang chờ xử lý. Vui lòng hoàn tất hoặc kiểm tra lại giao dịch hiện có.';
  }
  if (low.contains('hóa đơn này đã hoàn tất thanh toán') ||
      low.contains('bill is already paid')) {
    return 'Hóa đơn này đã được thanh toán đầy đủ.';
  }
  if (low.contains('hóa đơn đã bị hủy') ||
      low.contains('bill has been cancelled')) {
    return 'Hóa đơn đã bị hủy, không thể tạo liên kết thanh toán.';
  }
  if (low.contains('payos báo lỗi') ||
      low.contains('failed to create payment link')) {
    return 'Cổng thanh toán PayOS báo lỗi khi tạo liên kết thanh toán. Vui lòng thử lại sau.';
  }
  if (low.contains('không thể kết nối') && low.contains('payos')) {
    return 'Không thể kết nối đến cổng thanh toán PayOS. Vui lòng kiểm tra lại kết nối mạng.';
  }

  return msg;
}
