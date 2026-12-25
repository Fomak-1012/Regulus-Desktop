"""界面与命令行检查共用的外观取值。每项第一个值为默认。"""
import re

allowed = {'theme': ['auto','dark','light'], 'terminal':['original','match'],
           'dock':['pin','peek','hide'], 'top':['pin','peek','hide'],
           'clients':[True,False], 'arrange':['free','tile'], 'still':[False,True], 'opaque':[False,True],
           'zoom':[True,False], 'minIcon':[True,False], 'dockSize':['medium','small','large'],
           'percent':[True,False], 'seconds':[False,True], 'quiet':[False,True],
           'clipboard':[False,True],
           'shotTo':['file','clipboard'], 'shotDelay':[0,5,10], 'shotThumb':[True,False], 'shotCursor':[False,True]}
# 自由取值。pins 为 None 时由外壳给出默认顺序。
free = {'wallpaper': '', 'pins': None}
_entry = re.compile(r'[A-Za-z0-9_][\w.@+:-]{0,200}', re.ASCII)  # 冒号用于外壳自带的入口，如 regulus:apps

def defaults():
    return {**{k:v[0] for k,v in allowed.items()}, **free}

def accepts(key, value):
    """布尔与数字在 Python 中相等，因此同时核对类型。"""
    if key in allowed:
        return any(type(value) is type(v) and value == v for v in allowed[key])
    if key == 'wallpaper':
        return isinstance(value, str) and len(value) < 4096
    if key == 'pins':
        return value is None or (isinstance(value, list) and len(value) <= 40
                                 and all(isinstance(v, str) and _entry.fullmatch(v) for v in value)
                                 and len(set(value)) == len(value))
    return False

def valid(info):
    """未知字段来自其他版本，保留而不报错，便于升级与回退。"""
    return (isinstance(info, dict)
            and all(accepts(k, info[k]) for k in (*allowed, *free) if k in info))
