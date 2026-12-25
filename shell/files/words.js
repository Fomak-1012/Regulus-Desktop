.pragma library
// 应用传来的按钮与格式名称多为英文，常见的换成中文，其余原样显示。
const words = {
    "open": "打开", "save": "存储", "save as": "存储", "save as...": "存储", "select": "选取", "choose": "选取", "select folder": "选取", "choose folder": "选取", "ok": "好",
    "import": "导入", "export": "导出", "add": "添加", "upload": "上传", "attach": "附加", "insert": "插入", "create": "创建", "load": "载入",
    "all files": "所有文件", "all": "所有文件", "any files": "所有文件", "text files": "文本文件", "all text files": "所有文本文件", "plain text": "纯文本", "images": "图像", "image files": "图像", "all supported files": "所有支持的文件",
    "all documents": "所有文稿", "documents": "文稿", "pdf documents": "PDF 文稿", "pdf files": "PDF 文稿", "custom files": "应用指定的文件", "supported files": "支持的文件", "all supported formats": "所有支持的格式",
    "encoding": "编码", "character encoding": "字符编码", "line ending": "换行符", "line endings": "换行符", "automatically detected": "自动识别", "unchanged": "保持不变", "unix/linux (lf)": "Unix 与 Linux (LF)", "mac os classic (cr)": "传统回车格式 (CR)", "unix/linux": "Unix 与 Linux", "mac os classic": "传统回车格式",
    "open files read-only": "以只读方式打开", "open read-only": "以只读方式打开"
}
function of(text) { return words[text.trim().toLowerCase()] ?? text }
