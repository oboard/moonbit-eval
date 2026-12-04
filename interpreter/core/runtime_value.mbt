///|
/// 构造器字段 - 支持带标签和可变性
pub(all) struct ConstructorField {
  name : String? // 字段名称，None表示位置参数
  mut value : RuntimeValue // 字段值
  mutable : Bool // 是否可变
}

///|
/// 构造器值 - 包含构造器名称和字段
pub(all) struct ConstructorValue {
  name : String // 构造器名称
  fields : Array[ConstructorField] // 字段列表
}

///|
/// 运行时值 - 解释器实际操作的数据类型
pub(all) enum RuntimeValue {
  // 基本值类型
  Unit
  Bool(Bool)
  Int(Int32, raw~ : String?)
  UInt(UInt32)
  UInt16(UInt16)
  Int64(Int64)
  UInt64(UInt64)
  Float(Float)
  Double(Double)
  BigInt(BigInt)
  Char(Char)
  Byte(Byte)
  String(String)
  Bytes(Bytes)
  StringView(StringView)
  StringBuilder(StringBuilder)
  HashMap(@hashmap.HashMap[RuntimeValue, RuntimeValue])

  // 复合值类型
  Tuple(Array[RuntimeValue])
  Array(Array[RuntimeValue])
  FixedArray(FixedArray[RuntimeValue])
  ArrayView(ArrayView[RuntimeValue])
  UninitializedArray(UninitializedArray[RuntimeValue])
  Map(Map[RuntimeValue, RuntimeValue])

  // 结构类型 - 直接存储字段映射
  Object(WithType[Map[String, RuntimeValue]])

  // 函数类型 - 包含函数定义和捕获的环境（所有函数都是闭包）
  Fn(WithType[RuntimeFunction])

  // 构造函数调用 - 支持带标签参数和可变字段
  Constructor(WithType[ConstructorValue])

  // 异常处理 - 用于实现raise和try语句
  Exception(String) // 异常信息

  // 迭代器类型 - 用于实现内部迭代器
  Iter(Iter[RuntimeValue])

  // 双参数迭代器类型 - 用于实现带索引的迭代器
  Iter2(Iter2[RuntimeValue, RuntimeValue])

  // JSON 类型 - 用于 JSON 数据处理
  Json(Json)
}

///|
pub suberror ControlFlow {
  Raise(RuntimeValue)
  Continue(Array[RuntimeValue])
  Break(RuntimeValue)
  Return(RuntimeValue)
  Error(String)
}

///|
pub extend RuntimeValue with Compare::{op_lt, op_le, op_ge, compare, op_gt}

///|
pub impl Compare for RuntimeValue with fn compare(self, other) {
  match (self, other) {
    (Int(a, ..), Int(b, ..)) => a.compare(b)
    (UInt(a), UInt(b)) => a.compare(b)
    (Int64(a), Int64(b)) => a.compare(b)
    (UInt64(a), UInt64(b)) => a.compare(b)
    (Float(a), Float(b)) => a.compare(b)
    (Double(a), Double(b)) => a.compare(b)
    (BigInt(a), BigInt(b)) => a.compare(b)
    (String(a), String(b)) => a.compare(b)
    (Char(a), Char(b)) => a.compare(b)
    (Byte(a), Byte(b)) => a.compare(b)
    (Bytes(a), Bytes(b)) => a.compare(b)
    (StringView(a), StringView(b)) => a.compare(b)
    (StringBuilder(a), StringBuilder(b)) => a.to_string().compare(b.to_string())
    (Tuple(a), Tuple(b)) => a.compare(b)
    (Array(a), Array(b)) => a.compare(b)
    (Json(a), Json(b)) => a.stringify().compare(b.stringify())
    _ => abort("unable to compare")
  }
}

///|
pub extend RuntimeValue with Hash::{hash, hash_combine}

///|
pub impl Hash for RuntimeValue with fn hash_combine(
  self : RuntimeValue,
  hasher : Hasher,
) -> Unit {
  hasher.combine(self)
}

///|
pub extend RuntimeValue with Add::{add}

///|
pub impl Add for RuntimeValue with fn add(
  self : RuntimeValue,
  other : RuntimeValue,
) -> RuntimeValue {
  match (self, other) {
    (Int(a, ..), Int(b, ..)) => Int(a + b, raw=None)
    (UInt(a), UInt(b)) => UInt(a + b)
    (Int64(a), Int64(b)) => Int64(a + b)
    (UInt64(a), UInt64(b)) => UInt64(a + b)
    (Float(a), Float(b)) => Float(a + b)
    (Double(a), Double(b)) => Double(a + b)
    (BigInt(a), BigInt(b)) => BigInt(a + b)
    (String(a), String(b)) => String(a + b)
    (Char(a), Char(b)) => String(a.to_string() + b.to_string())
    (Byte(a), Byte(b)) => Byte(a + b)
    (Bytes(a), Bytes(b)) => Bytes(a + b)
    (StringView(a), StringView(b)) => StringView(a + b)
    (StringBuilder(a), StringBuilder(b)) => {
      let result = @builtin.StringBuilder()
      result.write_string(a.to_string())
      result.write_string(b.to_string())
      StringBuilder(result)
    }
    (StringBuilder(sb), String(s)) => {
      let result = @builtin.StringBuilder()
      result.write_string(sb.to_string())
      result.write_string(s)
      StringBuilder(result)
    }
    (String(s), StringBuilder(sb)) => {
      let result = @builtin.StringBuilder()
      result.write_string(s)
      result.write_string(sb.to_string())
      StringBuilder(result)
    }
    (Tuple(a), Tuple(b)) => Tuple(a + b)
    (Array(a), Array(b)) => Array(a + b)
    _ => abort("unable to add")
  }
}

///|
pub impl Hash for RuntimeValue with fn hash(self : RuntimeValue) -> Int32 {
  match self {
    Unit => 0
    Bool(b) => b.hash()
    Int(i, ..) => i.hash()
    UInt(u) => u.hash()
    Int64(i) => i.hash()
    UInt64(u) => u.hash()
    Float(f) => f.hash()
    Double(d) => d.hash()
    BigInt(b) => b.hash()
    Char(c) => c.hash()
    Byte(b) => b.hash()
    String(s) => s.hash()
    Bytes(b) => b.hash()
    StringView(sv) => sv.hash()
    Tuple(t) => t.hash()
    Array(a) => a.hash()
    Json(j) => j.stringify().hash()
    _ => abort("unable to hash")
  }
}

///|
pub extend RuntimeValue with ToJson::{to_json}

///|
/// 为 RuntimeValue 实现自定义的 ToJson trait
pub impl ToJson for RuntimeValue with fn to_json(self : RuntimeValue) -> Json {
  match self {
    Map(m) => @json.ToJson::to_json(m)
    Unit => Json::null()
    Bool(b) => @json.ToJson::to_json(b)
    Int(i, ..) => @json.ToJson::to_json(i)
    UInt(u) => @json.ToJson::to_json(u)
    Int64(i) => @json.ToJson::to_json(i)
    UInt16(u) => @json.ToJson::to_json(u)
    UInt64(u) => @json.ToJson::to_json(u)
    Float(f) => @json.ToJson::to_json(f)
    Double(d) => @json.ToJson::to_json(d)
    BigInt(b) => Json::string(b.to_string())
    Char(c) => @json.ToJson::to_json(c)
    Byte(b) => @json.ToJson::to_json(b)
    String(s) => @json.ToJson::to_json(s)
    Bytes(b) => @json.ToJson::to_json(b.to_string())
    StringView(sv) => @json.ToJson::to_json(sv)
    StringBuilder(sb) => @json.ToJson::to_json(sb.to_string())
    Tuple(t) => @json.ToJson::to_json(t)
    Array(a) => @json.ToJson::to_json(a)
    FixedArray(a) => @json.ToJson::to_json(a)
    ArrayView(a) => @json.ToJson::to_json(a)
    Object(s) => @json.ToJson::to_json(s.val)
    HashMap(m) => @json.to_json(m)
    Fn(f) =>
      Json::array([Json::string("function"), @json.ToJson::to_json(f.ty)])
    Constructor({ val: { name, fields, }, .. }) => {
      let args = fields.map(fn(field) { field.value })
      Json::array([Json::string(name), @json.ToJson::to_json(args)])
    }
    Exception(msg) =>
      Json::array([Json::string("exception"), Json::string(msg)])
    Iter(_) => ["iterator", Json::null()]
    Iter2(_) => ["iter2", Json::null()]
    UninitializedArray(_) => ["uninitialized_array", Json::null()]
    Json(j) => j
  }
}

///| 为 RuntimeValue 实现自定义的 Eq trait

///|
pub extend RuntimeValue with Eq::{not_equal, equal}

///|
/// 特别处理 Function 类型，通过函数签名比较相等性
pub impl Eq for RuntimeValue with fn equal(
  self : RuntimeValue,
  other : RuntimeValue,
) -> Bool {
  match (self, other) {
    // 基本值类型比较
    (Unit, Unit) => true
    (Bool(a), Bool(b)) => a == b
    (Int(a, ..), Int(b, ..)) => a == b
    (UInt(a), UInt(b)) => a == b
    (Int64(a), Int64(b)) => a == b
    (UInt64(a), UInt64(b)) => a == b
    (Float(a), Float(b)) => a == b
    (Double(a), Double(b)) => a == b
    (Char(a), Char(b)) => a == b
    (Byte(a), Byte(b)) => a == b
    (String(a), String(b)) => a == b
    (Bytes(a), Bytes(b)) => a == b
    (StringView(a), StringView(b)) => a == b
    (StringBuilder(a), StringBuilder(b)) => a.to_string() == b.to_string()

    // 复合值类型比较
    (Tuple(a), Tuple(b)) | (Array(a), Array(b)) => a == b

    // 结构类型比较
    (Object({ val: a, .. }), Object({ val: b, .. })) => a == b

    // 闭包类型的比较 - 比较函数签名和环境
    (Fn(a), Fn(b)) => compare_function_signatures(a, b)

    // 构造函数比较
    (
      Constructor({ val: { name: name_a, fields: fields_a, }, .. }),
      Constructor({ val: { name: name_b, fields: fields_b, }, .. }),
    ) =>
      if name_a != name_b || fields_a.length() != fields_b.length() {
        false
      } else {
        let mut all_equal = true
        for i = 0; i < fields_a.length(); i = i + 1 {
          if fields_a[i].value != fields_b[i].value {
            all_equal = false
            break
          }
        }
        all_equal
      }

    // 不同类型之间不相等
    _ => false
  }
}

///| 比较两个函数的签名是否相等

///|
/// 通过参数类型、返回类型等信息判断函数是否相同
fn compare_function_signatures(
  a : WithType[RuntimeFunction],
  b : WithType[RuntimeFunction],
) -> Bool {
  a.ty == b.ty
}

///|
fn parse_double(s : String) -> Double {
  try {
    // 支持十六进制浮点格式：0x3.243F6A8885A308CA8A54
    if s.has_prefix("0x") || s.has_prefix("0X") {
      match s.split(".").to_array() {
        [int_part, frac_part] => {
          let mut res = @string.parse_uint64(int_part, radix=0).to_double()
          let mut scale : Double = 1
          frac_part
          .to_array()
          .each(c => {
            let c = c.to_int()
            let d = match c {
              '0'..<='9' => c - '0'
              'a'..<='z' => c + (10 - 'a')
              'A'..<='Z' => c + (10 - 'A')
              _ => 0
            }
            scale /= 16
            res += d.to_double() * scale
          })
          res
        }
        [int_part] => @string.parse_uint64(int_part, radix=16).to_double()
        _ => 0
      }
    } else {
      @string.parse_double(s)
    }
  } catch {
    _ => 0.0
  }
}

///|
test "parse_double" {
  inspect(parse_double("0x3.243F6A8885A308CA8A54"), content="3.141592653589793")
}

///|
fn RuntimeValue::from_constant(c : @syntax.Constant) -> RuntimeValue {
  match c {
    Bool(b) => Bool(b)
    Int(s) => Int(@string.parse_int64(s).to_int() catch { _ => 0 }, raw=Some(s))
    UInt(s) => UInt(@string.parse_uint64(s).to_uint() catch { _ => 0U })
    Int64(s) => Int64(@string.parse_int64(s) catch { _ => 0L })
    UInt64(s) => UInt64(@string.parse_uint64(s) catch { _ => 0UL })
    Float(s) => Float(Float::from_double(parse_double(s)))
    Double(s) => Double(parse_double(s))
    Byte(s) => {
      let int_val = @string.parse_int64(s) catch { _ => 0 }
      Byte(int_val.to_byte())
    }
    Char(s) => {
      let builder = @builtin.StringBuilder()
      manualUnescape(s, builder)
      Char(builder.to_string().get_char(0).unwrap_or(' '))
    }
    String(s) => {
      let builder = @builtin.StringBuilder()
      manualUnescape(s.to_string_view(), builder)
      String(builder.to_string())
    }
    Regex(s) => String(s)
    BytesRegex(s) => String(s)
    BigInt(bigint) =>
      BigInt(
        @string.parse_bigint(bigint) catch {
          _ => @bigint.BigInt::from_int(0)
        },
      )
    Bytes(s) => {
      let builder = @builtin.StringBuilder()
      manualUnescape(s.to_string_view(), builder)
      Bytes(@encoding.encode(UTF8, builder.to_string()))
    }
  }
}

///|
/// 从@syntax.Type中提取简单的类型名
pub fn extract_type_name(ty : @syntax.Type) -> String {
  match ty {
    Name(constr_id={ id: Ident(name~), .. }, ..) => name
    Name(constr_id={ id: Dot(id~, ..), .. }, ..) => id
    _ => "Any"
  }
}

///|
/// 重载字面量转换 - 将默认类型的RuntimeValue转换为期望的类型
/// 遵循MoonBit重载字面量规则，同时支持模式匹配中的隐式转换
pub fn RuntimeValue::overload_literal(
  self : RuntimeValue,
  expected_type : String,
) -> RuntimeValue {
  match (self, expected_type) {
    // 数字字面量重载 (默认Int -> 其他数字类型)
    (Int(_, raw=Some(raw)), "UInt") =>
      UInt(@string.parse_uint64(raw).to_uint() catch { _ => 0U })
    (Int(_, raw=Some(raw)), "Int64") =>
      Int64(@string.parse_int64(raw) catch { _ => 0L })
    (Int(_, raw=Some(raw)), "UInt64") =>
      UInt64(@string.parse_uint64(raw) catch { _ => 0UL })
    (Int(_, raw=Some(raw)), "UInt16") =>
      UInt16(@string.parse_uint64(raw).to_uint16() catch { _ => 0 })
    (Int(i, ..), "Byte") => Byte(i.to_byte())
    (Int(i, ..), "Double") => Double(i.to_double())
    (Int(i, ..), "Float") => Float(Float::from_int(i))
    (Int(i, ..), "BigInt") => BigInt(BigInt::from_int(i))

    // 字符串字面量重载 (默认String -> Bytes)
    (String(s), "Bytes") => Bytes(@encoding.encode(UTF8, s))

    // 字符字面量重载 (默认Char -> Int/Byte)
    (Char(c), "Int") => Int(c.to_int(), raw=None)
    (Char(c), "Byte") => Byte(c.to_int().to_byte())

    // 浮点数字面量重载 (默认Double -> Float)
    (Double(d), "Float") => Float(Float::from_double(d))

    // JSON 类型重载 - 支持基本类型到 JSON 的转换
    (Int(i, ..), "Json") => Json(@json.ToJson::to_json(i))
    (Double(d), "Json") => Json(@json.ToJson::to_json(d))
    (String(s), "Json") => Json(@json.ToJson::to_json(s))
    (Bool(b), "Json") => Json(@json.ToJson::to_json(b))

    // Map 到 Json 的转换 - 处理对象字面量
    (Map(m), "Json") =>
      // 和其他基本类型一样的方法：使用 to_json() 转换
      Json(@json.ToJson::to_json(m))

    // Array 到 Json 的转换 - 处理数组字面量  
    (Array(arr), "Json") => {
      // 简单的转换：将 Array 转换为 Json 字符串表示
      let json_str = runtime_array_to_string(arr) // 这会生成类似 ["item1", "item2"] 的格式
      Json(@json.parse(json_str) catch { _ => return self })
    }

    // 模式匹配中的隐式转换
    (Array(arr), "ArrayView") => ArrayView(arr)

    // Array[Char] -> String 转换
    (Array(arr), "String") => {
      let chars = []
      for i = 0; i < arr.length(); i = i + 1 {
        match arr[i] {
          Char(c) => chars.push(c)
          _ => return self // 如果不是Char数组，返回原值
        }
      }
      String(String::from_array(chars))
    }

    // Array[Int] -> Bytes 转换
    (Array(arr), "Bytes") => {
      let bytes = []
      for i = 0; i < arr.length(); i = i + 1 {
        match arr[i] {
          Int(n, ..) => bytes.push(n.to_byte())
          Byte(b) => bytes.push(b)
          _ => return self // 如果不是Int数组，返回原值
        }
      }
      Bytes(Bytes::from_array(bytes))
    }

    // 如果类型匹配或无法转换，返回原值
    _ => self
  }
}

///|
/// 带期望类型的常量创建函数
pub fn RuntimeValue::from_constant_with_type(
  c : @syntax.Constant,
  expected_type : String?,
) -> RuntimeValue {
  let default_value = RuntimeValue::from_constant(c)
  match expected_type {
    Some(ty) => default_value.overload_literal(ty)
    None => default_value
  }
}

///|
fn compare_identifiers(a : @syntax.LongIdent, b : @syntax.LongIdent) -> Bool {
  match (a, b) {
    (Dot(pkg=pkg_a, id=id_a), Dot(pkg=pkg_b, id=id_b)) =>
      pkg_a == pkg_b && id_a == id_b
    (Ident(name=a), Ident(name=b)) => a == b
    _ => false
  }
}

///|
fn compare_types(
  a : @list.List[@syntax.Type],
  b : @list.List[@syntax.Type],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut tys_a = a
  let mut tys_b = b
  while true {
    match (tys_a, tys_b) {
      (More(ty_a, tail=tail_a), More(ty_b, tail=tail_b)) => {
        if !compare_type_signatures(ty_a, ty_b) {
          return false
        }
        tys_a = tail_a
        tys_b = tail_b
      }
      (Empty, Empty) => break
      _ => return false
    }
  }
  true
}

///|
/// 比较两个类型签名是否相等
fn compare_type_signatures(ty_a : @syntax.Type, ty_b : @syntax.Type) -> Bool {
  // 简化实现：对于函数签名比较，我们只做基本的类型匹配
  match (ty_a, ty_b) {
    (
      Name(constr_id={ id: id_a, .. }, tys=tys_a, ..),
      Name(constr_id={ id: id_b, .. }, tys=tys_b, ..),
    ) => compare_identifiers(id_a, id_b) && compare_types(tys_a, tys_b)
    (Arrow(..), Arrow(..)) => true
    (Tuple(tys=a, ..), Tuple(tys=b, ..)) => compare_types(a, b)
    (Option(ty=a, ..), Option(ty=b, ..)) => compare_type_signatures(a, b)
    (Any(..), Any(..)) => true
    (Object({ id: a, .. }), Object({ id: b, .. })) => compare_identifiers(a, b)
    _ => false
  }
}

///|
pub(all) struct RuntimeArgument {
  val : RuntimeValue
  kind : RuntimeArgumentKind
}

///|
pub(all) enum RuntimeArgumentKind {
  Positional
  Labelled(String)
  LabelledOption(String)
}

///|
pub fn RuntimeArgumentKind::from_syntax(
  arg : @syntax.ArgumentKind,
) -> RuntimeArgumentKind {
  match arg {
    Positional => Positional
    Labelled({ name, .. }) | LabelledPun({ name, .. }) => Labelled(name)
    LabelledOption(label={ name, .. }, ..)
    | LabelledOptionPun(label={ name, .. }, ..) => LabelledOption(name)
  }
}

///|
/// 检查值是否为引用类型
pub fn RuntimeValue::is_reference(self : RuntimeValue) -> Bool {
  match self {
    Object(_) => true
    Constructor(_) => true
    _ => false
  }
}

///|
/// 检查数组元素是否可以重载为指定类型
fn can_overload_array_elements(
  elements : Array[RuntimeValue],
  element_type : String,
) -> Bool {
  let mut all_match = true
  for elem in elements {
    match (elem, element_type) {
      (Int(_), "Byte") => continue
      (Char(_), "Char") => continue
      (Int(_), "Int") => continue
      (Double(_), "Double") => continue
      (String(_), "String") => continue
      _ => {
        all_match = false
        break
      }
    }
  }
  all_match
}

///|
/// 重载数组字面量 - 支持组合重载如[1,2,3] -> Bytes
pub fn RuntimeValue::overload_array_literal(
  self : RuntimeValue,
  expected_type : String,
) -> RuntimeValue {
  match (self, expected_type) {
    (Array(elements), "Bytes") =>
      if can_overload_array_elements(elements, "Byte") {
        let bytes = elements.map(fn(elem) {
          match elem.overload_literal("Byte") {
            Byte(b) => b
            _ => 0
          }
        })
        Bytes(Bytes::from_array(bytes))
      } else {
        self
      }
    (Array(elements), "String") =>
      if can_overload_array_elements(elements, "Char") {
        let chars = elements.map(fn(elem) {
          match elem {
            Char(c) => c
            _ => ' '
          }
        })
        String(String::from_array(chars))
      } else {
        self
      }
    (Array(elements), ty) if ty == "ArrayView" || ty.has_prefix("ArrayView[") =>
      ArrayView(elements[:])
    (Array(elements), ty) if ty == "FixedArray" || ty.has_prefix("FixedArray[") =>
      FixedArray(FixedArray::from_array(elements))
    (Array(elements), ty) if ty == "Iter" || ty.has_prefix("Iter[") =>
      Iter(elements.iter())
    _ => self
  }
}

///|
/// 检查值是否为可变类型
pub fn RuntimeValue::is_mutable(self : RuntimeValue) -> Bool {
  match self {
    Object(_) => true
    _ => false
  }
}

///|
fn runtime_array_to_string(values : Array[RuntimeValue]) -> String {
  let parts = values
    .map(val => {
      match val {
        String(s) => "\"\{s}\""
        _ => RuntimeValue::to_string(val)
      }
    })
    .join(", ")
  "[\{parts}]"
}

///|
fn runtime_hashmap_to_string(
  hashmap : @hashmap.HashMap[RuntimeValue, RuntimeValue],
) -> String {
  let sb = @builtin.StringBuilder()
  sb.write_string("HashMap::from_array([")
  hashmap.eachi((i, key, val) => {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string("(")
    sb.write_string(key.to_string())
    sb.write_string(", ")
    sb.write_string(val.to_string())
    sb.write_string(")")
  })
  sb.write_string("])")
  sb.to_string()
}

///|
pub extend RuntimeValue with Show::{to_string, output}

///|
pub impl Show for RuntimeValue with fn output(self, logger : &Logger) -> Unit {
  logger.write_string(self.to_string())
}

///|
/// 将RuntimeValue转换为字符串表示
pub impl Show for RuntimeValue with fn to_string(self) -> String {
  match self {
    Unit => "()"
    Bool(b) => b.to_string()
    Int(i, ..) => i.to_string()
    UInt(u) => u.to_string()
    UInt16(u) => u.to_string()
    Int64(i64) => i64.to_string()
    UInt64(u64) => u64.to_string()
    Float(f) => f.to_string()
    Double(d) => d.to_string()
    BigInt(b) => b.to_string()
    Char(c) => c.to_string()
    Byte(b) => b.to_int().to_string()
    String(s) => s
    Bytes(b) => b.to_string()
    StringView(sv) => sv.to_owned()
    StringBuilder(sb) => sb.to_string()
    Tuple(values) => {
      let parts = values.map(fn(v) { v.to_string() })
      "(" + parts.join(", ") + ")"
    }
    Array(values) => runtime_array_to_string(values)
    FixedArray(values) => {
      let parts = values
        .map(val => {
          match val {
            String(s) => "\"\{s}\""
            _ => val.to_string()
          }
        })
        .join(", ")
      "[\{parts}]"
    }
    ArrayView(values) => {
      let parts = values
        .map(val => {
          match val {
            String(s) => "\"\{s}\""
            _ => val.to_string()
          }
        })
        .join(", ")
      "[\{parts}]"
    }
    UninitializedArray(_) => "<uninitialized_array>"
    Map(entities) => {
      let parts = entities
        .map(fn(key, val) {
          let key_str = match key {
            String(s) => "\"\{s}\""
            _ => key.to_string()
          }
          let val_str = match val {
            String(s) => "\"\{s}\""
            _ => val.to_string()
          }
          "\{key_str}: \{val_str}"
        })
        .values()
        .join(", ")
      "{\{parts}}"
    }
    Object(fields) => {
      let parts = []
      fields.val.each(fn(field_name, field_value) {
        parts.push(field_name + ": " + field_value.to_string())
      })
      "\{self.get_type()}::{" + parts.join(", ") + "}"
    }
    HashMap(hashmap) => runtime_hashmap_to_string(hashmap)
    Constructor({ val: { name, fields, }, .. }) =>
      // Format constructor call with field names if present
      if fields.length() == 0 {
        "\{name}"
      } else {
        let arg_strs = fields.map(fn(field) {
          match field.name {
            Some(field_name) => field_name + "=" + field.value.to_string()
            None => field.value.to_string()
          }
        })
        name + "(" + arg_strs.join(", ") + ")"
      }
    Iter(_) => "<iterator>"
    Iter2(_) => "<iter2>"
    // 从函数中提取参数和返回类型信息
    Fn(func) => func.ty.to_string()
    Exception(msg) => "exception: " + msg
    Json(j) => j.stringify()
  }
}

///|
pub fn type_to_string(ty : @syntax.Type) -> String {
  match ty {
    Any(..) => "Any"
    Arrow(args~, res~, ..) => {
      let arg_strs = args.map(fn(arg) { type_to_string(arg) })
      "(" + arg_strs.to_array().join(", ") + ") -> " + type_to_string(res)
    }
    Tuple(tys~, ..) => {
      let type_strs = tys.map(fn(t) { type_to_string(t) })
      "(" + type_strs.to_array().join(", ") + ")"
    }
    Name(constr_id={ id: Ident(name~), .. }, tys~, ..) =>
      if tys.is_empty() {
        match name {
          "Int32" => "Int"
          "UInt32" => "UInt"
          "Float32" => "Float"
          _ => name
        }
      } else {
        // 泛型
        let type_strs = tys.map(fn(t) { type_to_string(t) })
        name + "[" + type_strs.to_array().join(", ") + "]"
      }
    Name(constr_id={ id: Dot(pkg~, id~), .. }, tys~, ..) =>
      if tys.is_empty() {
        if pkg == "" {
          id // 对于空包名，直接返回类型名
        } else {
          "@" + pkg + "." + id
        }
      } else {
        // 泛型
        let type_strs = tys.map(fn(t) { type_to_string(t) })
        let prefix = if pkg == "" { id } else { "@" + pkg + "." + id }
        prefix + "[" + type_strs.to_array().join(", ") + "]"
      }
    Option(ty~, ..) => type_to_string(ty) + "?"
    Object(_) => "Object"
  }
}

///|
/// 为 RuntimeValue 实现 iter2() 方法，返回双值迭代器
/// 根据 iter2.mbt 中的 iter2_iter_fn，应该返回 Iter，其中每个元素是元组
pub fn RuntimeValue::iter2(self : RuntimeValue) -> RuntimeValue {
  match self {
    Array(arr) => {
      let len = arr.length()
      let mut index = 0
      let iterator = Iter2(
        Iter(fn() {
          guard index < len else { None }
          let key = Int(index, raw=None)
          let value = arr[index]
          index += 1
          Some((key, value))
        }),
      )
      iterator
    }
    String(str) => {
      let chars = str.to_array()
      let len = chars.length()
      let mut index = 0
      let iterator = Iter2(
        Iter(fn() {
          guard index < len else { None }
          let key = Int(index, raw=None)
          let value = Char(chars[index])
          index += 1
          Some((key, value))
        }),
      )
      iterator
    }
    StringBuilder(sb) => {
      let str = sb.to_string()
      let chars = str.to_array()
      let len = chars.length()
      let mut index = 0
      let iterator = Iter2(
        Iter(fn() {
          guard index < len else { None }
          let key = Int(index, raw=None)
          let value = Char(chars[index])
          index += 1
          Some((key, value))
        }),
      )
      iterator
    }
    _ => {
      let iterator = Iter2(Iter(fn() { None }))
      iterator
    }
  }
}

///|
/// RuntimeValue 之间的中缀运算
pub fn runtime_value_infix(
  op : String,
  lhs : RuntimeValue,
  rhs : RuntimeValue,
) -> RuntimeValue {
  match (lhs, rhs) {
    // Int 运算
    (Int(left, ..), Char(right)) =>
      runtime_value_infix(
        op,
        Int(left, raw=None),
        Int(right.to_int(), raw=None),
      )
    (Char(left), Int(right, ..)) =>
      runtime_value_infix(
        op,
        Int(left.to_int(), raw=None),
        Int(right, raw=None),
      )
    (Int(left, ..), Int(right, ..)) =>
      match op {
        "+" => Int(left + right, raw=None)
        "-" => Int(left - right, raw=None)
        "*" => Int(left * right, raw=None)
        "/" => Int(left / right, raw=None)
        "%" => Int(left % right, raw=None)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        "<<" => Int(left << right, raw=None)
        ">>" => Int(left >> right, raw=None)
        "&" => Int(left & right, raw=None)
        "|" => Int(left | right, raw=None)
        "^" => Int(left ^ right, raw=None)
        // 增强赋值操作符 - 注意：这些操作符不应该在这里处理
        // 它们应该在解释器的 Infix 处理中被特殊处理
        "+=" | "-=" | "*=" | "/=" | "%=" => Unit
        _ => Unit
      }
    (Int(left, ..), Int64(right)) =>
      match op {
        "<<" | ">>" => Unit
        _ => runtime_value_infix(op, Int64(left.to_int64()), Int64(right))
      }
    (Int64(left), Int(right, ..)) =>
      match op {
        "<<" => Int64(left << right)
        ">>" => Int64(left >> right)
        _ => runtime_value_infix(op, Int64(left), Int64(right.to_int64()))
      }
    // Int64 运算
    (Int64(left), Int64(right)) =>
      match op {
        "+" => Int64(left + right)
        "-" => Int64(left - right)
        "*" => Int64(left * right)
        "/" => Int64(left / right)
        "%" => Int64(left % right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        "&" => Int64(left & right)
        "|" => Int64(left | right)
        "^" => Int64(left ^ right)
        _ => Unit
      }
    // UInt 运算
    (UInt(left), UInt(right)) =>
      match op {
        "+" => UInt(left + right)
        "-" => UInt(left - right)
        "*" => UInt(left * right)
        "/" => UInt(left / right)
        "%" => UInt(left % right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        "&" => UInt(left & right)
        "|" => UInt(left | right)
        "^" => UInt(left ^ right)
        _ => Unit
      }
    (UInt(left), Int(right, ..)) =>
      match op {
        "<<" => UInt(left << right)
        ">>" => UInt(left >> right)
        _ => Unit
      }
    // UInt64 运算
    (UInt64(left), UInt64(right)) =>
      match op {
        "+" => UInt64(left + right)
        "-" => UInt64(left - right)
        "*" => UInt64(left * right)
        "/" => UInt64(left / right)
        "%" => UInt64(left % right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        "&" => UInt64(left & right)
        "|" => UInt64(left | right)
        "^" => UInt64(left ^ right)
        _ => Unit
      }
    (UInt64(left), Int(right, ..)) =>
      match op {
        "<<" => UInt64(left << right)
        ">>" => UInt64(left >> right)
        _ => Unit
      }
    // Float 运算
    (Float(left), Float(right)) =>
      match op {
        "+" => Float(left + right)
        "-" => Float(left - right)
        "*" => Float(left * right)
        "/" => Float(left / right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        _ => Unit
      }
    // BigInt 运算
    (BigInt(left), BigInt(right)) =>
      match op {
        "+" => BigInt(left + right)
        "-" => BigInt(left - right)
        "*" => BigInt(left * right)
        "/" => BigInt(left / right)
        "%" => BigInt(left % right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        _ => Unit
      }
    // Byte 运算
    (Byte(left), Byte(right)) =>
      match op {
        "+" => Byte(left + right)
        "-" => Byte(left - right)
        "*" => Byte(left * right)
        "/" => Byte(left / right)
        "%" => Byte(left % right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "&" => Byte(left & right)
        "|" => Byte(left | right)
        "^" => Byte(left ^ right)
        _ => Unit
      }
    // UInt16 运算
    (UInt16(left), UInt16(right)) => {
      let li = left.to_int()
      let ri = right.to_int()
      match op {
        "+" => UInt16((li + ri).to_uint16())
        "-" => UInt16((li - ri).to_uint16())
        "*" => UInt16((li * ri).to_uint16())
        "/" => UInt16((li / ri).to_uint16())
        "%" => UInt16((li % ri).to_uint16())
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        _ => Unit
      }
    }
    // Double 运算
    (Double(left), Double(right)) =>
      match op {
        "+" => Double(left + right)
        "-" => Double(left - right)
        "*" => Double(left * right)
        "/" => Double(left / right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        _ => Unit
      }
    // Bool 运算
    (Bool(left), Bool(right)) =>
      match op {
        "&&" => Bool(left && right)
        "||" => Bool(left || right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    // String 运算
    (String(left), String(right)) =>
      match op {
        "+" => String(left + right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    // String 和 Char 混合运算
    (String(left), Char(right)) =>
      match op {
        "+" => String(left + right.to_string())
        "==" => Bool(false)
        "!=" => Bool(true)
        _ => Unit
      }
    (Char(left), String(right)) =>
      match op {
        "+" => String(left.to_string() + right)
        "==" => Bool(false)
        "!=" => Bool(true)
        _ => Unit
      }
    // Char 运算
    (Char(left), Char(right)) =>
      match op {
        "+" => String([left, right])
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        "<" => Bool(left < right)
        ">" => Bool(left > right)
        "<=" => Bool(left <= right)
        ">=" => Bool(left >= right)
        _ => Unit
      }
    // Bytes 运算
    (Bytes(left), Bytes(right)) =>
      match op {
        "+" => Bytes(left + right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    // StringView 运算
    (StringView(left), StringView(right)) =>
      match op {
        "+" => StringView(left + right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    (Array(left), Array(right)) =>
      match op {
        "+" => Array(left + right)
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    (Map(left), Map(right)) =>
      match op {
        "==" => Bool(left == right)
        "!=" => Bool(left != right)
        _ => Unit
      }
    _ => Unit
  }
}

///|
pub fn RuntimeValue::from_option(val : RuntimeValue?) -> RuntimeValue {
  match val {
    Some(x) =>
      Constructor({
        val: {
          name: "Some",
          fields: [{ name: None, value: x, mutable: false, }],
        },
        ty: RuntimeType::option(),
      })
    None =>
      Constructor({
        val: { name: "None", fields: [], },
        ty: RuntimeType::option(),
      })
  }
}

///|
pub fn RuntimeValue::from_result(
  val : Result[RuntimeValue, RuntimeValue],
) -> RuntimeValue {
  match val {
    Ok(x) =>
      Constructor({
        val: {
          name: "Ok",
          fields: [{ name: None, value: x, mutable: false, }],
        },
        ty: RuntimeType::result(),
      })
    Err(x) =>
      Constructor({
        val: {
          name: "Err",
          fields: [{ name: None, value: x, mutable: false, }],
        },
        ty: RuntimeType::result(),
      })
  }
}
