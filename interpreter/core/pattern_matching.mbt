///|
/// 模式匹配模块 - 处理所有模式匹配逻辑

///|
/// 执行match表达式的模式匹配（返回RuntimeValue）
pub fn ClosureInterpreter::pattern_match(
  self : ClosureInterpreter,
  value : RuntimeValue,
  cases : @list.List[@syntax.Case],
) -> RuntimeValue raise ControlFlow {
  self.push_scope(ControlFlow("match"))
  defer self.pop_scope()
  for i, case in cases {
    // 为每个case创建新的作用域
    if self.match_case(value, case.pattern) {
      return self.visit_scoped(case.body, ControlFlow("case \{i}"))
    }
  }
  self.error(
    "no match found for value: " +
    value.to_string() +
    " in patterns: [" +
    self.format_patterns(cases) +
    "]",
  )
}

///|
/// 检查两个常量是否相等
pub fn ClosureInterpreter::constants_equal(
  _self : ClosureInterpreter,
  c1 : @syntax.Constant,
  c2 : @syntax.Constant,
) -> Bool {
  match (c1, c2) {
    (Int(v1), Int(v2))
    | (Double(v1), Double(v2))
    | (String(v1), String(v2))
    | (Char(v1), Char(v2)) => v1 == v2
    (Bool(v1), Bool(v2)) => v1 == v2
    _ => false
  }
}

///|
/// 检查两个表达式是否相等（用于构造函数匹配）
pub fn ClosureInterpreter::constants_equal_expr(
  self : ClosureInterpreter,
  expr1 : @syntax.Expr,
  expr2 : @syntax.Expr,
) -> Bool {
  match (expr1, expr2) {
    (Constant(c=c1, ..), Constant(c=c2, ..)) => self.constants_equal(c1, c2)
    _ => false
  }
}

///|
/// 将模式转换为值（用于范围匹配）
pub fn RuntimeValue::from_pattern(pattern : @syntax.Pattern) -> RuntimeValue {
  match pattern {
    Constant(c~, ..) => RuntimeValue::from_constant(c)
    _ => Unit
  }
}

///|
/// 格式化模式列表为可读字符串
pub fn ClosureInterpreter::format_patterns(
  _self : ClosureInterpreter,
  cases : @list.List[@syntax.Case],
) -> String {
  let pattern_strs = []
  for case in cases {
    pattern_strs.push(format_pattern(case.pattern))
  }
  pattern_strs.join(", ")
}

///|
/// 将单个模式转换为可读字符串
fn format_pattern(pattern : @syntax.Pattern) -> String {
  match pattern {
    Constant(c~, ..) =>
      match c {
        Int(v) => v
        Bool(v) => v.to_string()
        String(v) => "\"" + v + "\""
        Double(v) => v
        Char(v) => "'" + v + "'"
        _ => "<constant>"
      }
    Any(..) => "_"
    Tuple(pats~, ..) => {
      let pat_strs = []
      for pat in pats {
        pat_strs.push(format_pattern(pat))
      }
      "(" + pat_strs.join(", ") + ")"
    }
    Array(pats~, ..) => {
      let pat_strs = []
      match pats {
        Closed(patterns) =>
          for state = patterns {
            match state {
              More(array_pat, tail=pat_tail) => {
                match array_pat {
                  Pattern(pat) => pat_strs.push(format_pattern(pat))
                  _ => pat_strs.push("<array_pattern>")
                }
                continue pat_tail
              }
              Empty => break
            }
          }
        _ => pat_strs.push("<array_pattern>")
      }
      "[" + pat_strs.join(", ") + "]"
    }
    Or(pat1~, pat2~, ..) => format_pattern(pat1) + " | " + format_pattern(pat2)
    Record(fields~, ..) => {
      let field_strs = []
      for field in fields {
        field_strs.push(field.label.name + ": " + format_pattern(field.pattern))
      }
      "{ " + field_strs.join(", ") + " }"
    }
    Range(lhs~, rhs~, kind~, ..) => {
      let lhs_str = format_pattern(lhs)
      let rhs_str = format_pattern(rhs)
      let op = if kind is Inclusive { "..=" } else { ".." }
      lhs_str + op + rhs_str
    }
    Constr(constr~, args~, ..) => {
      let name = constr.name.name
      match args {
        Some(arg_list) => {
          let arg_strs = []
          for arg in arg_list {
            arg_strs.push(format_pattern(arg.pat))
          }
          name + "(" + arg_strs.join(", ") + ")"
        }
        None => name
      }
    }
    _ => "<pattern>"
  }
}

///|
fn ClosureInterpreter::constructor_pattern_matches_type(
  self : ClosureInterpreter,
  value_type : RuntimeType,
  constr : @syntax.Constructor,
) -> Bool {
  match constr.extra_info {
    TypeName(type_name) =>
      self.with_ident(type_name.name, (pkg, name) => {
        let expected_type = pkg.find_static_type(name)
        if value_type == expected_type {
          true
        } else {
          match (value_type, expected_type) {
            (Any, _) | (_, Any) => true
            (Object(name=value_name, ..), Object(name=expected_name, ..)) =>
              value_name == expected_name
            (Name(name=value_name, ..), Name(name=expected_name, ..)) =>
              value_name == expected_name
            _ => false
          }
        }
      })
    TypeNameWithConstrPackage(type_name~, ..) =>
      self.with_ident(type_name.name, (pkg, name) => {
        let expected_type = pkg.find_static_type(name)
        if value_type == expected_type {
          true
        } else {
          match (value_type, expected_type) {
            (Any, _) | (_, Any) => true
            (Object(name=value_name, ..), Object(name=expected_name, ..)) =>
              value_name == expected_name
            (Name(name=value_name, ..), Name(name=expected_name, ..)) =>
              value_name == expected_name
            _ => false
          }
        }
      })
    Package(pkg_name) =>
      match value_type {
        Object(pkg~, ..) => pkg.name == self.find_pkg(pkg_name).name
        Name(pkg~, ..) => pkg.name == self.find_pkg(pkg_name).name
        _ => false
      }
    NoExtraInfo => true
  }
}

///|
/// 检查模式是否匹配给定的运行时值
pub fn ClosureInterpreter::match_case(
  self : ClosureInterpreter,
  value : RuntimeValue,
  pattern : @syntax.Pattern,
) -> Bool {
  fn match_array_pattern_list(
    patterns : @list.List[@syntax.ArrayPattern],
    values : Array[RuntimeValue],
    start : Int32,
  ) -> Bool {
    let mut index = start
    for state = patterns {
      match state {
        More(array_pat, tail=pat_tail) => {
          if index >= values.length() {
            return false
          }
          match array_pat {
            Pattern(pat) =>
              if !self.match_case(values[index], pat) {
                return false
              }
            _ => return false
          }
          index += 1
          continue pat_tail
        }
        Empty => break
      }
    }
    true
  }

  fn map_pattern_key(key : @syntax.Constant) -> RuntimeValue? {
    match key {
      String(str) => Some(String(str))
      Int(str) =>
        Some(Int(@string.parse_int(str), raw=None)) catch {
          _ => None
        }
      _ => None
    }
  }

  fn json_pattern_key(key : @syntax.Constant) -> String? {
    match key {
      String(str) => Some(str)
      _ => None
    }
  }

  fn match_json_constructor(
    json : Json,
    constr_name : String,
    pattern_args : @list.List[@syntax.ConstrPatArg]?,
  ) -> Bool {
    fn match_unary(value : RuntimeValue) -> Bool {
      match pattern_args {
        Some(More(arg, tail=Empty)) => self.match_case(value, arg.pat)
        _ => false
      }
    }
    match (json, constr_name, pattern_args) {
      (Null, "Null", None) => true
      (True, "True", None) => true
      (False, "False", None) => true
      (String(str), "String", _) => match_unary(String(str))
      (Number(num, ..), "Number", _) => match_unary(Double(num))
      (Array(arr), "Array", _) =>
        match_unary(Array(arr.map(item => Json(item))))
      (Object(obj), "Object", _) => {
        let map : Map[RuntimeValue, RuntimeValue] = @builtin.Map([])
        for key, item in obj {
          map.set(String(key), Json(item))
        }
        match_unary(Map(map))
      }
      _ => false
    }
  }

  match pattern {
    // 变量模式匹配（总是匹配，并绑定变量）
    Var({ name, .. }) => {
      self.current_pkg.env.set(name, value)
      true
    }
    Constraint(pat~, ty~, ..) =>
      // 首先尝试类型约束检查
      if self.current_pkg.check_type_constraint(value, ty) {
        // 类型检查通过，继续检查模式匹配
        self.match_case(value, pat)
      } else {
        // 类型不匹配，尝试字面量重载
        let expected_type = extract_type_name(ty)
        let converted_value = value.overload_literal(expected_type)
        // 如果转换成功（值发生了变化），使用转换后的值继续模式匹配
        if converted_value != value {
          // 重要：需要将转换后的值绑定到变量
          // 对于 Constraint 模式，我们需要先绑定转换后的值，然后检查内部模式
          let result = self.match_case(converted_value, pat)
          result
        } else {
          false
        }
      }

    // 常量模式匹配
    Constant(c=pattern_const, ..) =>
      match (value, pattern_const) {
        (Int(v, ..), Int(s)) => {
          let pattern_int = @string.parse_int(s) catch { _ => 0 }
          v == pattern_int
        }
        (Bool(v), Bool(b)) => v == b
        (String(v), String(s)) => v == s
        (Double(v), Double(s)) => {
          let pattern_double = @string.parse_double(s) catch { _ => 0.0 }
          v == pattern_double
        }
        (Char(v), Char(s)) => {
          let pattern_char = s.get_char(0).unwrap_or(' ')
          v == pattern_char
        }
        _ => false
      }

    // 通配符模式（总是匹配）
    Any(..) => true

    // Tuple模式匹配
    Tuple(pats~, ..) =>
      match value {
        Tuple(values) => {
          if values.length() != pats.length() {
            return false
          }
          let mut pat_list = pats
          let mut index = 0
          while true {
            match pat_list {
              More(pat, tail=pat_tail) => {
                if !self.match_case(values[index], pat) {
                  return false
                }
                pat_list = pat_tail
                index = index + 1
              }
              Empty => break
            }
          }
          true
        }
        _ => false
      }

    // Array模式匹配
    Array(pats~, ..) =>
      match value {
        Array(values) =>
          match pats {
            Closed(patterns) => {
              if values.length() != patterns.length() {
                return false
              }
              match_array_pattern_list(patterns, values, 0)
            }
            Open(left, right, binder) => {
              let left_len = left.length()
              let right_len = right.length()
              if values.length() < left_len + right_len {
                return false
              }
              if !match_array_pattern_list(left, values, 0) {
                return false
              }
              if !match_array_pattern_list(
                  right,
                  values,
                  values.length() - right_len,
                ) {
                return false
              }
              let rest_view = values[left_len:values.length() - right_len]
              let rest = @builtin.Array(capacity=rest_view.length())
              for item in rest_view {
                rest.push(item)
              }
              match binder {
                Binder(binder) =>
                  self.current_pkg.env.set(binder.name, Array(rest))
                BinderAs(binder) =>
                  self.current_pkg.env.set(binder.name, Array(rest))
                _ => ()
              }
              true
            }
          }
        _ => false
      }

    // Or模式匹配（任一模式匹配即可）
    Or(pat1~, pat2~, ..) =>
      self.match_case(value, pat1) || self.match_case(value, pat2)

    // Record模式匹配
    Record(fields=pat_fields, ..) =>
      match value {
        Object({ val: record_fields, .. }) => {
          for pat_field in pat_fields {
            match record_fields.get(pat_field.label.name) {
              Some(field_value) =>
                if !self.match_case(field_value, pat_field.pattern) {
                  return false
                }
              None => return false
            }
          }
          true
        }
        _ => false
      }
    Map(elems~, ..) =>
      match value {
        Map(values) => {
          for elem in elems {
            match map_pattern_key(elem.key) {
              Some(key) =>
                match values.get(key) {
                  Some(item) =>
                    if !self.match_case(item, elem.pat) {
                      return false
                    }
                  None => return false
                }
              None => return false
            }
          }
          true
        }
        Json(Object(values)) => {
          for elem in elems {
            match json_pattern_key(elem.key) {
              Some(key) =>
                match values.get(key) {
                  Some(item) =>
                    if !self.match_case(Json(item), elem.pat) {
                      return false
                    }
                  None => return false
                }
              None => return false
            }
          }
          true
        }
        _ => false
      }

    // Range模式匹配
    Range(lhs~, rhs~, kind~, ..) =>
      self.runtime_value_in_range(value, lhs, rhs, kind)

    // Constructor模式匹配
    Constr(constr~, args=pattern_args, ..) =>
      match value {
        Json(json) =>
          match_json_constructor(json, constr.name.name, pattern_args)
        Constructor({ val: { name, fields, }, ty, }) =>
          if name == constr.name.name &&
            self.constructor_pattern_matches_type(ty, constr) {
            // 检查参数匹配
            match pattern_args {
              // 无参数的构造函数，只需要名称匹配
              Some(More({ pat: Any(_), .. }, tail=Empty)) => true
              Some(pat_args) => {
                // 有参数的构造函数，需要递归匹配每个参数
                if fields.length() != pat_args.length() {
                  return false
                }
                let mut index = 0
                for state = pat_args {
                  match state {
                    More(pat_arg, tail=pat_tail) => {
                      // 提取参数模式并递归匹配
                      let arg_pattern = pat_arg.pat
                      if !self.match_case(fields[index].value, arg_pattern) {
                        return false
                      }
                      match pat_arg.kind {
                        Positional => ()
                        Labelled(label)
                        | LabelledPun(label)
                        | LabelledOption(label~, ..)
                        | LabelledOptionPun(label~, ..) =>
                          self.current_pkg.env.set(
                            label.name,
                            fields[index].value,
                          )
                      }
                      index += 1
                      continue pat_tail
                    }
                    Empty => break
                  }
                }
                true
              }
              None =>
                // 无参数的构造函数，只需要名称匹配
                fields.length() == 0
            }
          } else {
            false
          }
        _ => {
          // 查找构造函数对应的值
          let constr_runtime_value = self.current_pkg.env
            .find(constr.name.name)
            .unwrap_or(Unit)
          match (value, constr_runtime_value) {
            // 如果构造函数是常量值，直接比较
            (Int(v1, ..), Int(v2, ..)) => v1 == v2
            (Bool(v1), Bool(v2)) => v1 == v2
            (String(v1), String(v2)) => v1 == v2
            (Double(v1), Double(v2)) => v1 == v2
            (Char(v1), Char(v2)) => v1 == v2
            _ => false
          }
        }
      }

    // Alias模式匹配（as模式）
    Alias(pat~, alias_~, ..) =>
      // 先检查内部模式是否匹配
      if self.match_case(value, pat) {
        // 如果匹配成功，将值绑定到别名变量
        self.current_pkg.env.set(alias_.name, value)
        true
      } else {
        false
      }

    // 其他模式暂不支持
    _ => false
  }
}

///|
/// 检查 RuntimeValue 是否在指定范围内
pub fn ClosureInterpreter::runtime_value_in_range(
  self : ClosureInterpreter,
  value : RuntimeValue,
  lhs : @syntax.Pattern,
  rhs : @syntax.Pattern,
  kind : @syntax.RangeKind,
) -> Bool {
  let inclusive = kind is Inclusive
  // 将模式转换为运行时值
  let lhs_value = self.pattern_to_runtime_value(lhs)
  let rhs_value = self.pattern_to_runtime_value(rhs)
  match (value, lhs_value, rhs_value) {
    (Int(v, ..), Some(Int(start, ..)), Some(Int(end, ..))) =>
      if inclusive {
        v >= start && v <= end
      } else {
        v >= start && v < end
      }
    (Double(v), Some(Double(start)), Some(Double(end))) =>
      if inclusive {
        v >= start && v <= end
      } else {
        v >= start && v < end
      }
    (Char(v), Some(Char(start)), Some(Char(end))) =>
      if inclusive {
        v >= start && v <= end
      } else {
        v >= start && v < end
      }
    // 处理开放范围（如 _..<Zero 或 1..<_）
    (Int(v, ..), None, Some(Int(end, ..))) =>
      // 左边界是通配符，如 _..<Zero
      if inclusive {
        v <= end
      } else {
        v < end
      }
    (Int(v, ..), Some(Int(start, ..)), None) =>
      // 右边界是通配符，如 1..<_
      v >= start
    (Double(v), None, Some(Double(end))) =>
      if inclusive {
        v <= end
      } else {
        v < end
      }
    (Double(v), Some(Double(start)), None) => v >= start
    (Char(v), None, Some(Char(end))) =>
      if inclusive {
        v <= end
      } else {
        v < end
      }
    (Char(v), Some(Char(start)), None) => v >= start
    _ => false
  }
}

///|
/// 将模式转换为运行时值（用于范围检查等）
pub fn ClosureInterpreter::pattern_to_runtime_value(
  self : ClosureInterpreter,
  pattern : @syntax.Pattern,
) -> RuntimeValue? {
  match pattern {
    Constant(c~, ..) => Some(RuntimeValue::from_constant(c))
    Constr(constr~, ..) =>
      // 查找构造函数的值
      Some(self.current_pkg.find(constr.name.name).unwrap_or(Unit))
    Any(..) => None // 通配符表示开放边界
    _ => None
  }
}
