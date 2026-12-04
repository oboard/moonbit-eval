///|
let url_base = "https://moonbitlang-mooncakes.s3.us-west-2.amazonaws.com/user"

///|
pub(all) struct RuntimeModule {
  meta : ModuleInfo
  pkgs : Map[String, RuntimePackage]
  embedded_fns : Map[String, RuntimeFunction]
}

///|
/// 包元数据
#derive(Debug, ToJson, FromJson)
pub(all) struct ModuleInfo {
  name : String
  version : String?
  deps : Map[String, String]?
  readme : String?
  repository : String?
  license : String?
  keywords : Array[String]?
  description : String?
  source : String?
}

///|
pub extend ModuleInfo with @moonbitlang/core/debug.Debug::{to_repr}

///|
pub extend ModuleInfo with ToJson::{to_json}

///|
pub extend ModuleInfo with @moonbitlang/core/json.FromJson::{from_json}

///|
pub fn ModuleInfo::get_zip_url(self : ModuleInfo) -> String noraise {
  let v = self.version.map_or("", v => "/\{v}")
  "\{url_base}/\{self.name}\{v}.zip"
}

///|
/// Wrapper around @syntax.TraitDecl with placeholder ToJson implementation.
struct TraitDecl(@syntax.TraitDecl)

///|
impl ToJson for TraitDecl with fn to_json(self) {
  { "name": self.0.name.name }
}

///|
/// Wrapper around @syntax.TypeDecl with placeholder ToJson implementation
/// and optional constructor information introduced since 0.8.0.
struct TypeDecl(@syntax.TypeDecl)

///|
impl ToJson for TypeDecl with fn to_json(self) {
  { "name": self.0.tycon }
}

///|
#derive(ToJson)
pub(all) struct RuntimePackage {
  name : String
  traits : Map[String, TraitDecl]
  // 函数别名存储 - 存储函数名到其实际实现的映射
  fn_aliases : Map[String, RuntimeValue]
  type_aliases : Map[String, WithType[TypeDecl]]
  // trait 别名存储 - 存储 trait 名到其实际实现的映射
  trait_aliases : Map[String, WithType[TraitDecl]]
  // 存根 - 存储函数名到其实际实现的映射
  stubs : Map[String, String]
  // 类型定义
  type_definitions : Map[String, TypeDecl]
  // 类型派生的trait映射 - 存储类型名到其derive的trait列表
  type_derived_traits : Map[String, Array[String]] // type_name -> [trait_name]
  struct_constrs : Map[String, String]
  // 构造函数集合 - 存储构造函数名
  constructors : Map[String, String] // constructor_name -> type_name
  struct_methods : Map[String, Map[String, RuntimeValue]]
  // trait 方法存储 - 存储 trait_id -> method_name -> function
  trait_methods : Map[String, Map[String, RuntimeValue]]
  values : Map[String, RuntimeValue]
  mut env : RuntimeEnvironment
  deps : Map[String, RuntimePackage]
  files : Map[String, String]
  mut loaded : Bool
}

///|
pub extend RuntimePackage with ToJson::{to_json}

///|
/// 模块元数据构造函数
pub fn ModuleInfo::new(
  name : String,
  version? : String,
  readme? : String,
  repository? : String,
  license? : String,
  keywords? : Array[String],
  description? : String,
  source? : String,
  deps? : Map[String, String],
) -> ModuleInfo {
  {
    name,
    version,
    deps,
    readme,
    repository,
    license,
    keywords,
    description,
    source,
  }
}

///|
pub fn RuntimePackage::new(
  pkg : String,
  deps? : Map[String, RuntimePackage],
  files? : Map[String, String],
) -> RuntimePackage {
  let env = RuntimeEnvironment::new()
  {
    name: pkg,
    traits: {},
    stubs: core_stubs,
    type_definitions: {},
    type_derived_traits: {},
    constructors: {},
    struct_methods: {},
    type_aliases: {},
    trait_aliases: {},
    fn_aliases: {},
    trait_methods: {},
    values: {},
    env,
    deps: deps.unwrap_or({}),
    files: files.unwrap_or({}),
    loaded: false,
    struct_constrs: {},
  }
}

///|
pub fn RuntimePackage::find(
  self : RuntimePackage,
  name : String,
) -> RuntimeValue? {
  match self.env.find(name) {
    None => self.values.get(name)
    v => v
  }
}

///|
/// 构造 Constructor
pub fn RuntimePackage::cons(
  self : RuntimePackage,
  name : String,
  args : Array[RuntimeValue],
) -> RuntimeValue {
  let fields = args.map(value => { name: None, value, mutable: false, })
  Constructor({ val: { name, fields, }, ty: self.find_static_type(name), })
}

///|
/// 构造带标签参数的 Constructor
pub fn RuntimePackage::cons_with_labels(
  self : RuntimePackage,
  name : String,
  labeled_args : Array[(String?, RuntimeValue, Bool)], // (label, value, mutable)
) -> RuntimeValue {
  let fields = labeled_args.map(fn(arg) {
    let (label, value, mutable) = arg
    { name: label, value, mutable, }
  })
  Constructor({ val: { name, fields, }, ty: self.find_static_type(name), })
}

///|
///
/// 检查名称是否为构造函数
pub fn RuntimePackage::is_constructor(
  self : RuntimePackage,
  name : String,
) -> Bool {
  // 直接检查构造函数集合
  self.constructors.contains(name)
}
