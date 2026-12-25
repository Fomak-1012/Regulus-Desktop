// 把线条定义合成为单一轮廓。标准输入每行一条指令，坐标已由调用方转为绝对的 M L C Z。
//   N 名称            开始一个图标
//   S 线宽 路径       描边并合并，圆头圆角
//   F 路径            填充并合并
//   K 线宽 路径       以描边形状挖空
//   X 路径            以填充形状挖空
#include <QPainterPath>
#include <QPainterPathStroker>
#include <QStringList>
#include <QTextStream>
#include <cstdio>
static constexpr double scale = 24;
static QPainterPath parse(const QStringList &t, int i) {
    QPainterPath p;
    p.setFillRule(Qt::WindingFill);
    auto n = [&] { return t[i++].toDouble() * scale; };
    while (i < t.size()) {
        const QString c = t[i++];
        if (c == "M") { double x = n(), y = n(); p.moveTo(x, y); }
        else if (c == "L") { double x = n(), y = n(); p.lineTo(x, y); }
        else if (c == "C") { double a = n(), b = n(), d = n(), e = n(), x = n(), y = n(); p.cubicTo(a, b, d, e, x, y); }
        else if (c == "Z") p.closeSubpath();
    }
    return p;
}
// 描边器给出的轮廓绕向一致，直接叠加后以非零规则填充就是并集，曲线得以保留。
static QPainterPath stroke(const QPainterPath &p, double w) {
    QPainterPathStroker s;
    s.setWidth(w * scale);
    s.setCapStyle(Qt::RoundCap);
    s.setJoinStyle(Qt::RoundJoin);
    s.setCurveThreshold(.02);
    return s.createStroke(p);
}
static double area(const QPainterPath &p) {
    double sum = 0;
    for (const auto &poly : p.toSubpathPolygons())
        for (int i = 0; i + 1 < poly.size(); ++i) sum += poly[i].x() * poly[i + 1].y() - poly[i + 1].x() * poly[i].y();
    return sum;
}
static QPainterPath likeStroke(const QPainterPath &p) {
    static const double sign = [] { QPainterPath l; l.moveTo(0, 0); l.lineTo(100, 0); return area(stroke(l, 1)); }();
    return area(p) * sign < 0 ? p.toReversed() : p;
}
static QString text(const QPainterPath &path) {
    QString o;
    auto f = [&](double v) { QString s = QString::number(v / scale, 'f', 3); while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) { bool dot = s.endsWith('.'); s.chop(1); if (dot) break; } return s == "-0" ? QString("0") : s; };
    for (int i = 0; i < path.elementCount(); ++i) {
        const auto e = path.elementAt(i);
        if (e.isMoveTo()) o += (i ? "Z" : "") + QString("M") + f(e.x) + " " + f(e.y);
        else if (e.isLineTo()) o += "L" + f(e.x) + " " + f(e.y);
        else { const auto b = path.elementAt(i + 1), c = path.elementAt(i + 2); i += 2;
            o += "C" + f(e.x) + " " + f(e.y) + " " + f(b.x) + " " + f(b.y) + " " + f(c.x) + " " + f(c.y); }
    }
    return o + "Z";
}
int main() {
    QTextStream in(stdin), out(stdout);
    QString name, line;
    QPainterPath sum;
    bool cut = false;
    auto flush = [&] { if (!name.isEmpty()) out << name << '\t' << (cut ? "evenodd" : "nonzero") << '\t' << text(sum) << '\n'; };
    auto add = [&](const QPainterPath &p) { if (cut) sum = sum.united(p.simplified()); else sum.addPath(p); };
    auto remove = [&](const QPainterPath &p) { sum.setFillRule(Qt::WindingFill); sum = (cut ? sum : sum.simplified()).subtracted(p.simplified()); cut = true; };
    while (in.readLineInto(&line)) {
        const QStringList t = line.split(' ', Qt::SkipEmptyParts);
        if (t.isEmpty()) continue;
        if (t[0] == "N") { flush(); name = t[1]; sum = QPainterPath(); sum.setFillRule(Qt::WindingFill); cut = false; }
        else if (t[0] == "S") add(stroke(parse(t, 2), t[1].toDouble()));
        else if (t[0] == "F") add(likeStroke(parse(t, 1)));
        else if (t[0] == "K") remove(stroke(parse(t, 2), t[1].toDouble()));
        else if (t[0] == "X") remove(parse(t, 1));
    }
    flush();
}
