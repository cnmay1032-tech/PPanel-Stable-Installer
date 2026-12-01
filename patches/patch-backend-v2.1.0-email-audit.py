from pathlib import Path

def replace_once(path, old, new):
    p = Path(path)
    source = p.read_text()
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"{path}: expected exactly one patch anchor, found {count}")
    p.write_text(source.replace(old, new, 1))

replace_once(
    "internal/module/platform/entity/log/log.go",
    '''\tmessage.Metadata = sanitizeRequestMetadata(message.Metadata)
\tmessage.To = logger.RedactedValue
\tsafeContent := map[string]any{"redacted": true}
\tif emailType, ok := message.Content["email_type"].(string); ok && safeMessageCategory(emailType) {
\t\tsafeContent["email_type"] = emailType
\t}
\tswitch taskID := message.Content["batch_task_id"].(type) {
\tcase int, int8, int16, int32, int64, uint, uint8, uint16, uint32, uint64, float32, float64:
\t\tsafeContent["batch_task_id"] = taskID
\t}
\tmessage.Content = safeContent
\tif message.Template != "" {
\t\tmessage.Template = logger.RedactedValue
\t}
\t// Retain only fixed operational categories. Historical custom subjects can
\t// contain names, addresses or one-time credentials and must not be exposed.
\tif !safeMessageCategory(message.Subject) {
\t\tmessage.Subject = logger.RedactedValue
\t}
\treturn message''',
    '''\tmessage.Metadata = sanitizeRequestMetadata(message.Metadata)
\t// Email delivery logs retain destination and rendered content for
\t// troubleshooting. Credential-like values are removed by the email sender
\t// before this record reaches the audit boundary. SMS callers still pass
\t// redacted destination and content explicitly.
\tmessage.To = requestmeta.Bound(message.To, 320)
\tmessage.Subject = requestmeta.Bound(message.Subject, 998)
\tsafeContent := make(map[string]any)
\tif redacted, ok := message.Content["redacted"].(bool); ok && redacted {
\t\tsafeContent["redacted"] = true
\t}
\tif emailType, ok := message.Content["email_type"].(string); ok && safeMessageCategory(emailType) {
\t\tsafeContent["email_type"] = emailType
\t}
\tif body, ok := message.Content["body"].(string); ok && body != "" {
\t\tsafeContent["body"] = requestmeta.Bound(body, 64*1024)
\t}
\tswitch taskID := message.Content["batch_task_id"].(type) {
\tcase int, int8, int16, int32, int64, uint, uint8, uint16, uint32, uint64, float32, float64:
\t\tsafeContent["batch_task_id"] = taskID
\t}
\tmessage.Content = safeContent
\tif message.Template != "" {
\t\tmessage.Template = logger.RedactedValue
\t}
\treturn message'''
)

replace_once(
    "internal/module/platform/entity/log/log_test.go",
    '''\t\t\t\t\tContent:  map[string]any{"code": "123456", "body": "private body"},
\t\t\t\t\tTemplate: "private template",
\t\t\t\t\tStatus:   1,
\t\t\t\t}).Marshal()
\t\t\t},
\t\t\tsecrets: []string{"person@example.com", "123456", "private body", "private template"},''',
    '''\t\t\t\t\tContent:  map[string]any{"code": "123456", "body": "Rendered message body"},
\t\t\t\t\tTemplate: "private template",
\t\t\t\t\tStatus:   1,
\t\t\t\t}).Marshal()
\t\t\t},
\t\t\tsecrets: []string{"123456", "private template"},
			riskMetadata: []string{"person@example.com", "Hello person@example.com", "Rendered message body"},'''
)
replace_once(
    "internal/module/platform/entity/log/log_test.go",
    '''\tif message.To != logger.RedactedValue || message.Subject != logger.RedactedValue || message.Template != logger.RedactedValue || message.Content["redacted"] != true || message.Platform != "smtp" || message.Status != 1 {
\t\tt.Fatalf("legacy message audit was not safely decoded: %+v", message)
\t}''',
    '''\tif message.To != "person@example.com" || message.Subject != "Hello" || message.Template != logger.RedactedValue || message.Content["code"] != nil || message.Content["redacted"] != nil || message.Platform != "smtp" || message.Status != 1 {
\t\tt.Fatalf("message audit fields were not safely decoded: %+v", message)
\t}'''
)

replace_once(
    "internal/transport/task/email/send_email.go",
    '''\t"context"
\t"encoding/json"
\t"text/template"''',
    '''\t"context"
\t"encoding/json"
\t"fmt"
\t"sort"
\t"strings"
\t"text/template"'''
)
replace_once(
    "internal/transport/task/email/send_email.go",
    '''// emailLogContent is the message-log content of a notification: its type
// only, since the template data may hold names, addresses or one-time codes.
func emailLogContent(emailType string, _ map[string]any) map[string]any {
\treturn map[string]any{"redacted": true, "email_type": emailType}
}''',
    '''// emailLogContent records the rendered message for operational
// troubleshooting. Credential-like template values are removed first.
func emailLogContent(emailType, body string, data map[string]any) map[string]any {
\tsafeBody := redactSensitiveEmailValues(body, data)
\treturn map[string]any{"email_type": emailType, "body": safeBody, "redacted": safeBody != body}
}

func sensitiveEmailField(key string) bool {
\tkey = strings.ToLower(strings.NewReplacer("_", "", "-", "", ".", "").Replace(key))
\tfor _, marker := range []string{"code", "otp", "password", "passwd", "token", "secret", "credential", "authorization", "apikey", "privatekey", "reset"} {
\t\tif strings.Contains(key, marker) {
\t\t\treturn true
\t\t}
\t}
\treturn false
}

func collectSensitiveEmailValues(data map[string]any, values *[]string) {
\tfor key, value := range data {
\t\tif sensitiveEmailField(key) {
\t\t\tif text := strings.TrimSpace(fmt.Sprint(value)); text != "" && text != "<nil>" && len(text) >= 4 {
\t\t\t\t*values = append(*values, text)
\t\t\t}
\t\t}
\t\tswitch nested := value.(type) {
\t\tcase map[string]any:
\t\t\tcollectSensitiveEmailValues(nested, values)
\t\tcase []any:
\t\t\tfor _, item := range nested {
\t\t\t\tif child, ok := item.(map[string]any); ok {
\t\t\t\t\tcollectSensitiveEmailValues(child, values)
\t\t\t\t}
\t\t\t}
\t\t}
\t}
}

func redactSensitiveEmailValues(text string, data map[string]any) string {
\tvar values []string
\tcollectSensitiveEmailValues(data, &values)
\tsort.Slice(values, func(i, j int) bool { return len(values[i]) > len(values[j]) })
\tfor _, value := range values {
\t\ttext = strings.ReplaceAll(text, value, "[REDACTED]")
\t}
\treturn text
}'''
)
replace_once(
    "internal/transport/task/email/send_email.go",
    '''\tsubject := resolveSubject(ctx, subjectTemplate, payload.Subject, payload.Content)
\tmessageLog := log.Message{
\t\tMetadata: payload.Metadata,
\t\tPlatform: emailConfig.Platform,
\t\tTo:       logger.RedactedValue,
\t\t// Subjects are operator-controlled templates and may interpolate names,
\t\t// addresses or one-time credentials. Keep only the notification type in
\t\t// the audit record; the actual subject is used solely for delivery.
\t\tSubject: payload.Type,
\t\tContent: emailLogContent(payload.Type, payload.Content),
\t\tStatus:  0, // attempted; finalized after the provider call
\t}''',
    '''\tsubject := resolveSubject(ctx, subjectTemplate, payload.Subject, payload.Content)
\tmessageLog := log.Message{
\t\tMetadata: payload.Metadata,
\t\tPlatform: emailConfig.Platform,
\t\tTo:       payload.Email,
\t\tSubject:  redactSensitiveEmailValues(subject, payload.Content),
\t\tContent:  emailLogContent(payload.Type, content, payload.Content),
\t\tStatus:  0, // attempted; finalized after the provider call
\t}'''
)

replace_once(
    "internal/transport/task/email/send_email_test.go",
    '''\t"encoding/json"
\t"testing"''',
    '''\t"encoding/json"
\t"strings"
\t"testing"'''
)
replace_once(
    "internal/transport/task/email/send_email_test.go",
    '''func TestEmailLogContentRedactsVerificationCode(t *testing.T) {
\tcontent := map[string]any{"Code": "123456", "SiteName": "Example"}

\tredacted := emailLogContent(taskqueue.EmailTypeVerify, content)
\tif redacted["redacted"] != true {
\t\tt.Fatalf("verification log content = %#v", redacted)
\t}
\tif _, ok := redacted["Code"]; ok {
\t\tt.Fatalf("verification log contains code: %#v", redacted)
\t}
\tif content["Code"] != "123456" {
\t\tt.Fatalf("rendering content was mutated: %#v", content)
\t}
}''',
    '''func TestEmailLogContentRedactsVerificationCode(t *testing.T) {
\tdata := map[string]any{"Code": "123456", "SiteName": "Example"}
\tlogged := emailLogContent(taskqueue.EmailTypeVerify, "Your verification code is 123456. Welcome to Example.", data)
\tif logged["redacted"] != true {
\t\tt.Fatalf("verification log should be marked redacted = %#v", logged)
\t}
\tbody, _ := logged["body"].(string)
\tif strings.Contains(body, "123456") || !strings.Contains(body, "[REDACTED]") || !strings.Contains(body, "Welcome to Example") {
\t\tt.Fatalf("verification log body was not safely retained: %#v", logged)
\t}
\tif data["Code"] != "123456" {
\t\tt.Fatalf("rendering data was mutated: %#v", data)
\t}
}

func TestEmailLogContentKeepsOrdinaryRenderedContent(t *testing.T) {
\tbody := "<p>Hello User, your plan expires tomorrow.</p>"
\tlogged := emailLogContent(taskqueue.EmailTypeMaintenance, body, map[string]any{"Name": "User"})
\tif logged["redacted"] != false || logged["body"] != body {
\t\tt.Fatalf("ordinary email body should remain readable: %#v", logged)
\t}
}'''
)
replace_once(
    "internal/transport/task/email/send_email_test.go",
    '''func TestEmailLogContentRedactsNonVerificationContent(t *testing.T) {
\tcontent := map[string]any{"message": "maintenance"}

\tif got := emailLogContent(taskqueue.EmailTypeMaintenance, content); got["redacted"] != true || got["email_type"] != taskqueue.EmailTypeMaintenance {
\t\tt.Fatalf("non-verification log content = %#v", got)
\t}
}''',
    '''func TestEmailLogContentRedactsNonVerificationContent(t *testing.T) {
\tgot := emailLogContent(taskqueue.EmailTypeMaintenance, "Maintenance notice", map[string]any{"message": "maintenance"})
\tif got["redacted"] != false || got["email_type"] != taskqueue.EmailTypeMaintenance || got["body"] != "Maintenance notice" {
\t\tt.Fatalf("non-verification log content = %#v", got)
\t}
}'''
)
replace_once(
    "internal/module/platform/entity/log/encoding_test.go",
    r'''	"message":             "{\"client_ip\":\"203.0.113.7\",\"user_agent\":\"RiskClient/1.0\",\"actor_id\":9,\"ip_country_code\":\"SG\",\"ip_country\":\"Singapore\",\"ip_region\":\"Central\",\"ip_city\":\"Singapore\",\"ip_asn\":13335,\"ip_as_organization\":\"Cloudflare\",\"to\":\"[REDACTED]\",\"subject\":\"verify\",\"content\":{\"email_type\":\"verify\",\"redacted\":true},\"platform\":\"smtp\",\"template\":\"[REDACTED]\",\"status\":1}",''',
    r'''	"message":             "{\"client_ip\":\"203.0.113.7\",\"user_agent\":\"RiskClient/1.0\",\"actor_id\":9,\"ip_country_code\":\"SG\",\"ip_country\":\"Singapore\",\"ip_region\":\"Central\",\"ip_city\":\"Singapore\",\"ip_asn\":13335,\"ip_as_organization\":\"Cloudflare\",\"to\":\"user@example.com\",\"subject\":\"verify\",\"content\":{\"email_type\":\"verify\"},\"platform\":\"smtp\",\"template\":\"[REDACTED]\",\"status\":1}",'''
)
print("Applied email audit patch to backend v2.1.0 source.")
