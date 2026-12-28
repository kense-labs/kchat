namespace admission_http;

import kboot_http;
import server.domain.admin_policy;
import server.interfaces.http_envelope;

fn deny(resp: kboot_http::Response&, code: i32) {
    if code == admin_policy::LOGIN_CLOSED { http_envelope::err_json(resp, 403, code, "当前应用已关闭登录"); }
    else if code == admin_policy::REGISTRATION_CLOSED { http_envelope::err_json(resp, 403, code, "当前应用已关闭注册"); }
    else if code == admin_policy::PENDING { http_envelope::err_json(resp, 403, code, "注册申请已提交，管理员审核通过后请重新登录"); }
    else if code == admin_policy::REJECTED { http_envelope::err_json(resp, 403, code, "注册申请未通过，请联系管理员"); }
    else { http_envelope::err_json(resp, 503, admin_policy::UNAVAILABLE, "登录策略暂时不可用"); }
}
