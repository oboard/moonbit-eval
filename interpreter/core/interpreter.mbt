///|
/// 支持引用系统和泛型的解释器
pub(all) struct ClosureInterpreter {
  extern_fns : Map[String, RuntimeFunction]
  // embedded函数存储 - 全局函数
  embedded_fns : Map[String, RuntimeFunction]
  // embedded方法存储 - 按类型组织的embedded方法定义
  embedded_methods : Map[String, Map[String, RuntimeFunction]]
  main_pkg : RuntimePackage
  module_pkgs : Map[String, RuntimePackage]
  mut current_pkg : RuntimePackage
  // 调用栈跟踪
  call_stack : Array[RuntimeLocation]
}

///|
pub fn ClosureInterpreter::new() -> ClosureInterpreter {
  let main = RuntimePackage::new("main")
  main.deps.set("builtin", moonbitlang_core_builtin_module)
  main.deps.set("moonbitlang/core/builtin", moonbitlang_core_builtin_module)
  main.deps.set("fs", fs_package)
  let self = {
    extern_fns: {},
    embedded_fns: core_embedded_code,
    embedded_methods: core_embedded_methods,
    main_pkg: main,
    module_pkgs: {},
    current_pkg: main,
    call_stack: [],
  }
  self.load_package(moonbitlang_core_builtin_module)
  self.load_package(main)
  self
}

///|
pub fn ClosureInterpreter::load_declared_imports(
  self : ClosureInterpreter,
  imports : Array[PackageImport],
) -> String? {
  for item in imports {
    let pkg = match self.current_pkg.deps.get(item.path) {
      Some(pkg) => pkg
      None =>
        match self.main_pkg.deps.get(item.path) {
          Some(pkg) => pkg
          None =>
            match self.module_pkgs.get(item.path) {
              Some(pkg) => pkg
              None =>
                match core_modules.get(item.path) {
                  Some(pkg) => pkg
                  None => return Some("import package \{item.path} not found")
                }
            }
        }
    }
    let alias_ = item.alias_.unwrap_or(item.path)
    self.current_pkg.deps.set(alias_, pkg)
    self.current_pkg.deps.set(item.path, pkg)
    self.load_package(pkg)
  }
  None
}

///|
fn package_alias(pkg_name : String) -> String {
  let parts = pkg_name.split("/").to_array()
  parts[parts.length() - 1].to_owned()
}

///|
pub fn ClosureInterpreter::register_package(
  self : ClosureInterpreter,
  name : String,
  pkg : RuntimePackage,
) -> Unit {
  self.module_pkgs.set(name, pkg)
  self.module_pkgs.set(pkg.name, pkg)
  self.module_pkgs.set(package_alias(pkg.name), pkg)
}

///|
pub fn ClosureInterpreter::load_module(
  self : ClosureInterpreter,
  mod : RuntimeModule,
) -> Unit {
  for name, func in mod.embedded_fns {
    self.embedded_fns.set(name, func)
  }
  for name, pkg in mod.pkgs {
    self.register_package(name, pkg)
  }
  if mod.pkgs.get("async") is Some(pkg) {
    self.current_pkg.deps.set("async", pkg)
    self.current_pkg.deps.set(pkg.name, pkg)
    self.load_package(pkg)
  }
}

///|
pub fn ClosureInterpreter::load_package(
  self : ClosureInterpreter,
  pkg : RuntimePackage,
  target~ : String = "wasm",
) -> Unit {
  if pkg.loaded {
    return
  }
  pkg.loaded = true
  // load dependencies
  for dep in pkg.deps.values() {
    self.load_package(dep)
  }
  // filter target source file
  if pkg.files.get("moon.pkg.json") is Some(pkg_file) {
    try {
      if @json.parse(pkg_file) is { "targets": Object(targets_map), .. } {
        for file_name, option_json in targets_map {
          let option_list = if option_json is Array(arr) {
            arr.map(i => if i is String(s) { s } else { "" })
          } else {
            continue
          }
          match
            (option_list.get(0) is Some("not"), option_list.contains(target)) {
            (true, true) => pkg.files.remove(file_name)
            (false, false) => pkg.files.remove(file_name)
            _ => ()
          }
        }
      }
    } catch {
      _ => ()
    }
  }
  let old_module = self.current_pkg
  self.current_pkg = pkg
  defer {
    self.current_pkg = old_module
  }
  for file_name, code in pkg.files {
    if file_name.has_suffix(".mbt") {
      self.top_eval(code)
    }
  }
}

///|
pub fn ClosureInterpreter::run_main(
  self : ClosureInterpreter,
) -> RuntimeValue raise ControlFlow {
  match self.current_pkg.find("main") {
    Some(Fn(func)) => self.call(func.val, self.current_pkg, [])
    Some(_) => self.error("@\{self.current_pkg.name}.main is not a function")
    None => Unit
  }
}

///|
pub fn ClosureInterpreter::run_top_test(
  self : ClosureInterpreter,
  expr : @syntax.Expr,
  is_async : @moonbitlang/lexer/basic.Location?,
) -> RuntimeValue {
  self.run_top_test_checked(expr, is_async) catch {
    _ => Unit
  }
}

///|
pub fn ClosureInterpreter::run_top_test_checked(
  self : ClosureInterpreter,
  expr : @syntax.Expr,
  is_async : @moonbitlang/lexer/basic.Location?,
) -> RuntimeValue raise ControlFlow {
  if is_async is Some(_) {
    let mut result = Unit
    let mut raised : ControlFlow? = None
    @host.run_async(() => {
      try {
        result = self.visit(expr)
      } catch {
        e => raised = Some(e)
      }
    })
    match raised {
      Some(e) => raise e
      None => result
    }
  } else {
    self.visit(expr)
  }
}

///|
pub fn ClosureInterpreter::add_extern_fn(
  self : ClosureInterpreter,
  name : String,
  f : RuntimeFunction,
) -> Unit {
  self.extern_fns.set(name, f)
}

///|
pub fn ClosureInterpreter::add_embedded_fn(
  self : ClosureInterpreter,
  name : String,
  f : RuntimeFunction,
) -> Unit {
  self.embedded_fns.set(name, f)
}

///|
pub fn ClosureInterpreter::add_embedded_method(
  self : ClosureInterpreter,
  type_name : String,
  method_name : String,
  f : RuntimeFunction,
) -> Unit {
  if !self.embedded_methods.contains(type_name) {
    self.embedded_methods.set(type_name, {})
  }
  self.embedded_methods.get(type_name).unwrap().set(method_name, f)
}

///|
pub fn RuntimePackage::find_stub(
  self : RuntimePackage,
  name : String,
) -> String {
  self.stubs.get(name).unwrap_or(name)
}

///|
pub fn ClosureInterpreter::top_eval(
  self : ClosureInterpreter,
  code : String,
) -> Unit {
  let import_result = parse_package_imports(code)
  self.load_declared_imports(import_result.imports) |> ignore
  let code = normalize_v092_syntax(import_result.code)
  let (impls, _diagnostics) = @moonbitlang/parser.parse_string(
    code,
    parser=Handrolled,
  )
  impls.each(node => self.top_visit(node) |> ignore)
}

///|
pub fn ClosureInterpreter::top_visit(
  self : ClosureInterpreter,
  node : @syntax.Impl,
) -> RuntimeValue {
  match node {
    TopView(_) => Unit
    TopExtend(_) | TopImport(_) => Unit
    TopUsing(pkg~, names~, ..) => {
      let mod = self.find_pkg(pkg.name)
      for using_name in names {
        let alias_target = using_name.0
        let using_kind = using_name.1
        let local_name = alias_target.binder.name
        let source_name = alias_target.target
          .map(l => l.name)
          .unwrap_or(local_name)
        match using_kind {
          Trait =>
            if mod.traits.get(source_name) is Some(target_value) {
              self.current_pkg.trait_aliases.set(local_name, {
                val: target_value,
                ty: Object(pkg=mod, name=source_name),
              })
            }
          Type =>
            if mod.type_definitions.get(source_name) is Some(target_value) {
              self.current_pkg.type_aliases.set(local_name, {
                val: target_value,
                ty: Object(pkg=mod, name=source_name),
              })
            }
          Value =>
            if mod.find(source_name) is Some(target_value) {
              self.current_pkg.fn_aliases.set(local_name, target_value)
              self.current_pkg.set(local_name, target_value)
            }
        }
      } nobreak {
        Unit
      }
    }
    TopImpl(self_ty~, trait_~, method_name~, params~, body~, ..) => {
      // 处理 trait 实现，如 impl Show for A with to_string
      let type_name = match self_ty {
        Some(Name(constr_id={ id: Ident(name~), .. }, ..)) => Some(name)
        Some(Name(constr_id={ id: Dot(id~, ..), .. }, ..)) => Some(id)
        _ => None // 无法确定类型名，但仍需处理 trait 方法
      }
      let trait_name = match trait_.name {
        Ident(name~) => name
        Dot(id~, ..) => id
      }
      let method_name = method_name.name

      // 从 body 中提取函数实现
      match body {
        DeclBody(expr~) => {
          // 构造函数对象
          let func = @syntax.Func::{
            parameters: params,
            params_loc: dummy_loc(),
            body: expr,
            return_type: None,
            error_type: NoErrorType,
            kind: Lambda,
            is_async: None,
            nocancel_: None,
            loc: dummy_loc(),
          }

          // 如果能确定类型名，将 trait 方法注册为结构体方法
          match type_name {
            Some(name) =>
              self.define_struct_method(
                self.current_pkg,
                name,
                method_name,
                func,
              )
            None => () // 无法确定类型名时不注册到具体类型，但仍处理 trait
          }
          self.current_pkg.define_trait_method(
            trait_name,
            method_name,
            Fn(self.create_function(func, self.current_pkg)),
          )
          Unit
        }
        _ => Unit
      }
    }
    TopTest(_) => Unit
    TopImplRelation(_) => Unit
    // 处理顶层常量定义（如 const Zero = 0）
    TopLetDef(binder~, expr~, ..) => {
      let value = self.visit(expr) catch { _ => Unit }
      let name = binder.name
      self.current_pkg.env.set(name, value)
      value
    }
    TopTypeDef(def) => {
      match def {
        { tycon, params, components, deriving, .. } => {
          self.current_pkg.type_definitions.set(tycon, def)

          // 处理泛型类型参数
          let type_params = []
          for param in params {
            match param {
              { name, .. } => type_params.push(name)
            }
          } nobreak {
            ()
          }

          // 保存deriving信息到type_derived_traits
          let derived_traits = []
          for derive_directive in deriving {
            derived_traits.push(
              match derive_directive.type_name.name {
                Ident(name~) => name
                Dot(id~, ..) => id
              },
            )
          } nobreak {
            ()
          }
          if derived_traits.length() > 0 {
            self.current_pkg.type_derived_traits.set(tycon, derived_traits)
          }

          // 注册枚举构造函数到运行时环境
          match components {
            Variant(constructors) =>
              for constr in constructors {
                let constr_name = constr.name.name
                // 将构造函数注册到constructors集合中
                self.current_pkg.constructors.set(constr_name, tycon)
              } nobreak {
                ()
              }
            _ => () // Record类型不需要注册构造函数
          }
        }
      }
      Unit
    }

    // 处理顶层函数定义，包括结构体方法和embedded函数
    TopFuncDef(fun_decl~, decl_body~, where_clause=_, loc~) => {
      // 从fun_decl中提取函数名
      let func_name = fun_decl.name.name
      let attrs = fun_decl.attrs
      let type_name = match fun_decl.type_name {
        Some({ name: Ident(name=type_name), .. }) => Some(type_name)
        Some({ name: Dot(id=type_name, ..), .. }) => Some(type_name)
        None =>
          match fun_decl.decl_params {
            Some(More(Positional(ty=Some(ty), ..), ..)) =>
              Some(extract_type_name(ty))
            _ =>
              match fun_decl.return_type {
                Some(ty) if type_to_string(ty) == func_name => Some(func_name)
                _ => None
              }
          }
      }
      let effective_func_name = match (func_name, type_name) {
        ("", Some(type_name)) => type_name
        _ => func_name
      }

      // 处理泛型函数的类型参数
      let type_params = []
      for quantifier in fun_decl.quantifiers {
        match quantifier {
          { name, .. } => type_params.push(name)
        }
      } nobreak {
        ()
      }

      // 从decl_body中提取函数体
      match decl_body {
        DeclBody(expr~) => {
          // 如果是泛型函数，需要在函数调用时进行类型参数绑定
          // TODO: 实现泛型函数的类型参数推导机制

          // 保持原始的返回类型，不在这里进行推导
          let inferred_return_type = fun_decl.return_type
          let func = @syntax.Func::{
            parameters: fun_decl.decl_params.unwrap_or(List([])),
            params_loc: loc,
            body: expr,
            return_type: inferred_return_type,
            error_type: fun_decl.error_type,
            kind: Lambda,
            is_async: fun_decl.is_async,
            nocancel_: None,
            loc,
          }
          if type_name is Some(type_name) {
            self.define_struct_method(
              self.current_pkg,
              type_name,
              effective_func_name,
              func,
            )
            if type_name == effective_func_name {
              self.current_pkg.struct_constrs.set(
                type_name, effective_func_name,
              )
            }
          }
          let func_value = Fn(
            self.create_function(
              func,
              self.current_pkg,
              name=effective_func_name,
            ),
          )
          if effective_func_name != "" {
            self.current_pkg.set(effective_func_name, func_value)
          }
          // 处理alias属性，将别名映射到函数
          attrs.each(attr => {
            match attr {
              {
                parsed: Some(
                  Apply(
                    { name: "alias", .. },
                    More(Expr(Ident({ name: alias_name, .. })), ..),
                  ),
                ),
                ..
              } =>
                // println("\{alias_name} -> \{func_name}")
                self.current_pkg.fn_aliases.set(alias_name, func_value)
              _ => ()
            }
          })
        }
        // 处理embedded函数声明
        DeclStubs(stubs) =>
          match stubs {
            Embedded(code=CodeString(code_str), ..) => {
              let func = self.embedded_fns.get(code_str)
              if func is Some(func) {
                let func_value = Fn({ val: func, ty: Internal, })
                self.current_pkg.set(func_name, func_value)
                if type_name is Some(type_name) {
                  self.add_embedded_method(type_name, func_name, func)
                }
                attrs.each(attr => {
                  match attr {
                    {
                      parsed: Some(
                        Apply(
                          { name: "alias", .. },
                          More(Expr(Ident({ name: alias_name, .. })), ..),
                        ),
                      ),
                      ..
                    } => self.current_pkg.fn_aliases.set(alias_name, func_value)
                    _ => ()
                  }
                })
              }
            }
            _ => ()
          }
        DeclNone => ()
      }
      Unit
    }
    // 处理顶层表达式（如单独的变量引用、函数调用等）
    TopExpr(expr~, ..) => self.visit(expr) catch { _ => Unit } // : Binder
    // : @list.List[TypeVarConstraint]
    // : @list.List[TraitMethodDecl]
    // : Visibility
    // : Location
    // : @list.List[Attribute]
    // : DocString
    TopTrait(decl) => {
      self.current_pkg.traits.set(decl.name.name, decl)
      Unit
    }
    // _ => self.error("TopExpr: unimplemented:" + @json.to_json(node).stringify())
  }
}

///|
pub fn[A] ClosureInterpreter::error(
  self : ClosureInterpreter,
  msg : String,
) -> A raise ControlFlow {
  raise Error("\{self.lookup_current_function()}\{msg}")
}

///|
/// 从模式中推导类型
pub fn ClosureInterpreter::infer_pattern_type(
  _ : ClosureInterpreter,
  pattern : @syntax.Pattern,
) -> String? {
  match pattern {
    // 类型注解模式，如 x : Int
    Constraint(pat=_, ty~, ..) =>
      // 从类型中提取类型名
      match ty {
        Name(constr_id={ id: Ident(name=type_name), .. }, ..) => Some(type_name)
        Name(constr_id={ id: Dot(id=type_name, ..), .. }, ..) => Some(type_name)
        _ => None
      }
    // 变量模式，无法推导类型
    Var({ name: _, .. }) => None
    // 构造函数模式，如 Some(x)
    Constr(constr~, ..) => {
      let constr_name = constr.name.name
      // 根据构造函数名推导类型
      match constr_name {
        "Some" | "None" => Some("Option")
        "Ok" | "Err" => Some("Result")
        _ => None
      }
    }
    // 其他模式暂不支持类型推导
    _ => None
  }
}

///|
/// 带期望类型的访问语法树节点
pub fn ClosureInterpreter::visit(
  self : ClosureInterpreter,
  node : @syntax.Expr,
  expected_type? : String,
) -> RuntimeValue raise ControlFlow {
  match node {
    // 处理常量 - 支持重载字面量
    Constant(c~, ..) => RuntimeValue::from_constant_with_type(c, expected_type)

    // 处理变量标识符
    Ident(id={ name, .. }, ..) =>
      self.with_ident(name, (pkg, name) => {
        // 首先检查是否为构造函数
        if pkg.is_constructor(name) {
          // 如果是构造函数，直接创建零参数构造函数实例
          pkg.cons(name, [])
        } else {
          // 否则查找变量值
          match pkg.find(name) {
            Some(v) => v
            None => self.error("variable @\{pkg.name}.\{name} not found")
          }
        }
      })

    // 处理中缀表达式（如 1+1）
    Infix(op~, lhs~, rhs~, ..) => self.visit_infix_expression(op.name, lhs, rhs)

    // 处理一元表达式
    Unary(op~, expr~, ..) => self.visit_unary_expression(op.name, expr)
    // 处理记录创建
    Record(type_name~, fields~, ..) =>
      self.visit_record_creation(type_name, fields)
    ArraySpread(elems~, ..) =>
      match expected_type {
        Some(ty) if ty == "Iter" || ty.has_prefix("Iter[") =>
          self.visit_array_spread_as_iter(elems)
        Some(ty) => self.visit_array_spread(elems).overload_array_literal(ty)
        None => self.visit_array_spread(elems)
      }
    ArrayGetSlice(array~, start_index~, end_index~, ..) => {
      let self_value = self.visit(array)
      let start = match start_index {
        Some(expr) => Some(self.visit(expr))
        _ => None
      }
      let end = match end_index {
        Some(expr) => Some(self.visit(expr))
        _ => None
      }
      match self_value {
        Array(arr) =>
          ArrayView(
            match (start, end) {
              (Some(Int(start, ..)), Some(Int(end, ..))) => arr[start:end]
              (Some(Int(start, ..)), None) => arr[start:]
              (None, Some(Int(end, ..))) => arr[:end]
              _ => arr[:]
            },
          )
        // 调用op_as_view
        _ => {
          let ty = self_value.get_type()
          match ty.find_method("op_as_view") {
            Some((pkg, Fn(func))) =>
              self.call(func.val, pkg, [
                { val: self_value, kind: Positional, },
                { val: start.unwrap_or(Unit), kind: LabelledOption("start"), },
                { val: end.unwrap_or(Unit), kind: LabelledOption("end"), },
              ])
            Some(_) =>
              self.error("\{ty.to_string()}::op_as_view is not a function")
            None => self.error("\{ty.to_string()}::op_as_view not found")
          }
        }
      }
    }
    ArraySet(array~, index~, value~, ..) =>
      self.visit_array_set(array, index, value)
    ArrayAugmentedSet(array~, index~, op~, value~, ..) => {
      let array_value = self.visit(array)
      match array_value {
        Array(arr) => {
          let index = self.visit(index)
          match (index, op) {
            (Int(index, ..), { name: Ident(name=op), .. }) => {
              let value = self.visit(value)
              arr[index] = runtime_value_infix(op, arr[index], value)
            }
            _ => ()
          }
        }
        _ => ()
      }
      Unit
    }
    // 处理元组
    Tuple(exprs~, ..) => self.visit_tuple(exprs)

    // 处理数组 - 支持重载字面量
    Array(exprs~, ..) => {
      let array_result = self.visit_array(exprs, expected_type)
      match expected_type {
        Some(ty) => array_result.overload_array_literal(ty)
        None => array_result
      }
    }
    ListComprehension(kind~, guard_~, body~, ..) => {
      let result = self.visit_list_comprehension(
        kind, guard_, body, expected_type,
      )
      match expected_type {
        Some(ty) => result.overload_array_literal(ty)
        None => result
      }
    }

    // 处理函数 - 闭包应该捕获对环境的引用以支持可变变量
    Function(func~, ..) => Fn(self.create_function(func, self.current_pkg))

    // 处理 Let 绑定
    Let(pattern~, expr~, body~, ..) => {
      let value = match pattern {
        Constraint(ty~, ..) =>
          self.visit(expr, expected_type=type_to_string(ty))
        _ => self.visit(expr)
      }
      ignore(self.match_case(value, pattern))
      self.visit(body)
    }

    // 处理可变变量声明
    LetMut(binder={ name, .. }, expr~, body~, ..) => {
      let runtime_value = self.visit(expr)
      self.push_scope(LetMut(name))
      self.current_pkg.env.set_mutable_variable(name, runtime_value)
      // 执行body部分，这是关键！
      self.visit(body)
    }

    // 处理函数定义
    LetFn(name={ name, .. }, func~, body~, ..) => {
      self.current_pkg.env.set(
        name,
        Fn(self.create_function(func, self.current_pkg)),
      )
      match body {
        Unit(..) => Fn(self.create_function(func, self.current_pkg))
        _ => self.visit(body)
      }
    }
    LetAnd(bindings~, body~, ..) => {
      // Create a shared environment for all mutually recursive functions
      let shared_env = self.current_pkg.env.create_closure_env()

      // First pass: Create placeholder closures in the shared environment
      for binding in bindings {
        let name = binding.0.name
        // Initialize with a placeholder closure that will be updated
        shared_env.set(name, Unit)
      }

      // Second pass: Create actual closures with the shared environment
      for binding in bindings {
        let name = binding.0.name
        let func = binding.2
        shared_env.update(
          name,
          Fn(self.create_function(func, self.current_pkg, name~)),
        )
      }

      // Add all closures to current environment
      for binding in bindings {
        let name = binding.0.name
        self.current_pkg.env.set(name, shared_env.find(name).unwrap_or(Unit))
      }
      self.visit(body)
    }

    // 处理赋值操作
    Assign(var_={ name, .. }, expr~, augmented_by~, ..) =>
      self.with_ident(name, (pkg, name) => {
        let new_value = match augmented_by {
          Some(op) => {
            let current_value = pkg.find(name).unwrap_or(Unit)
            match op.name {
              Ident(name=op_name) => {
                let rhs_value = self.visit(expr)
                runtime_value_infix(op_name, current_value, rhs_value)
              }
              _ => self.visit(expr)
            }
          }
          None => self.visit(expr)
        }
        pkg.env.update(name, new_value)
        Unit
      })

    // 处理函数调用
    Apply(func~, args~, ..) => self.visit_apply(func, args)

    // 处理 if 表达式
    If(cond~, ifso~, ifnot~, ..) => self.visit_if(cond, ifso, ifnot)

    // 处理 match 表达式
    Match(expr~, cases~, ..) => {
      let expr_runtime = self.visit(expr)
      self.pattern_match(expr_runtime, cases)
    }

    // 处理字段访问
    Field(record~, accessor~, ..) => self.visit_field(record, accessor)

    // 处理方法调用 (DotApply)
    DotApply(self=self_expr, method_name~, args~, return_self~, ..) => {
      let self_value = self.visit(self_expr)
      let res = self.method_call(self_value, method_name.name, args)
      if return_self {
        self_value
      } else {
        res
      }
    }

    // 索引访问 (ArrayGet)
    ArrayGet(array~, index~, ..) => {
      let array_val = self.visit(array)
      let index_val = self.visit(index)
      match (array_val, index_val) {
        (Array(values), Int(index_num, ..)) => values[index_num]
        (ArrayView(values), Int(index_num, ..)) => values[index_num]
        (UninitializedArray(values), Int(index_num, ..)) => values[index_num]
        (Map(values), index) =>
          match values.get(index) {
            Some(value) => value
            None => self.error("MapGet: not found")
          }
        _ => self.error("ArrayGet: \{array_val}[\{index_val}] not implemented")
      }
    }

    // 处理管道表达式 (Pipe) - 将左侧值作为右侧函数的第一个参数
    Pipe(lhs~, rhs~, ..) =>
      match rhs {
        // 处理简单函数调用，如 5 |> ignore
        Ident(id={ name, .. }, ..) => {
          let pipe_args = @list.cons(
            @syntax.Argument::{ value: lhs, kind: Positional, },
            List([]),
          )
          self.call_by_name(name, pipe_args)
        }
        // 处理方法调用，如 [] |> Array::push(5)
        Apply(func~, args~, ..) => {
          let pipe_args = @list.cons(
            @syntax.Argument::{ value: lhs, kind: Positional, },
            args,
          )
          match func {
            Method(type_name~, method_name~, ..) =>
              self.with_ident(type_name.name, (pkg, type_name) => {
                self.execute_static_method_call(
                  pkg.find_static_type(type_name),
                  method_name.name,
                  pipe_args,
                )
              })
            Ident(id={ name, .. }, ..) => {
              // 处理函数调用，如 5 |> func(arg1, arg2)
              let pipe_args = @list.cons(
                @syntax.Argument::{ value: lhs, kind: Positional, },
                args,
              )
              self.call_by_name(name, pipe_args)
            }
            _ => panic()
          }
        }
        _ => panic()
      }

    // 处理序列表达式
    Sequence(exprs~, last_expr~, ..) => {
      for expr in exprs {
        let result = self.visit(expr)
        match result {
          Exception(_) => return result
          _ => continue
        }
      }
      self.visit(last_expr)
    }
    Guard(cond~, otherwise~, body~, ..) =>
      self.visit_guard(cond, otherwise, body)
    Defer(expr~, body~, ..) => self.visit_defer(expr, body)
    Is(expr~, pat~, ..) => Bool(self.match_case(self.visit(expr), pat))

    // 处理分组表达式
    Group(expr~, ..) => self.visit(expr)

    // 控制流表达式 - 委托给control_flow.mbt
    For(binders~, condition~, continue_block~, body~, for_else~, ..) =>
      self.visit_for(binders, condition, continue_block, body, for_else)
    While(loop_cond~, loop_body~, while_else~, ..) =>
      self.visit_while(loop_cond, loop_body, while_else)

    // 处理字段赋值 (Mutate)
    Mutate(record~, accessor~, field~, augmented_by~, ..) =>
      self.visit_mutate(record, accessor, field, augmented_by)

    // 处理 Continue 表达式
    Continue(args~, ..) => {
      let continue_args = args.map(arg => self.visit(arg)).to_array()
      raise Continue(continue_args)
    }

    // 处理单独的构造函数表达式，如 None
    Constr(constr~, ..) => {
      let name = constr.name.name
      match constr.extra_info {
        TypeName(ty_name) =>
          self.with_ident(ty_name.name, (pkg, _name) => pkg.cons(name, []))
        Package(pkg) =>
          self.find_pkg(pkg).env
          .find(name)
          .unwrap_or(self.find_pkg(pkg).cons(name, []))
        _ =>
          self.current_pkg.env
          .find(name)
          .unwrap_or(self.current_pkg.cons(name, []))
      }
    }
    // 处理 Break 表达式
    Break(arg~, ..) =>
      match arg {
        Some(expr) => {
          let break_value = self.visit(expr)
          raise Break(break_value)
        }
        None => raise Break(Unit)
      }

    // 处理 Return 表达式
    Return(return_value~, ..) =>
      raise match return_value {
        Some(expr) => Return(self.visit(expr))
        None => Return(Unit)
      }

    // 处理 Raise 表达式
    Raise(err_value~, ..) => raise Raise(self.visit(err_value))

    // 处理 Try 表达式
    Try(body~, catch_~, ..) => self.visit_try(body, catch_)

    // 处理 TryOperator 表达式 (try!)
    TryOperator(body~, kind~, ..) => {
      let result = self.visit(body)
      match (result, kind) {
        (Exception(_), Exclamation) => result // try! 传播异常
        _ => result
      }
    }

    // 处理 As 表达式 (trait casting)
    As(expr~, trait_~, ..) => {
      let value = self.visit(expr)
      self.with_ident(trait_.name, fn(_env, name) {
        // 使用重载字面量函数进行类型转换
        value.overload_literal(name)
      })
    }
    RecordUpdate(record~, fields~, ..) =>
      self.visit_record_update(record, fields)
    Method(type_name~, method_name~, ..) =>
      self.with_ident(type_name.name, (pkg, ty_name) => {
        // 查找用户定义的静态方法
        match pkg.struct_methods.get(ty_name) {
          Some(methods) =>
            match methods.get(method_name.name) {
              Some(func) => func
              None =>
                self.error("method \{ty_name}:\{method_name.name} not found")
            }
          None => self.error("type \{ty_name} not found")
        }
      })
    Map(elems~, ..) => {
      let map = elems
        .map(elem => {
          (RuntimeValue::from_constant(elem.key), self.visit(elem.expr))
        })
        .iter()
        |> Map::from_iter
      Map(map)
    }
    // 模板字符串中断
    Interp(elems~, ..) => self.visit_interp(elems)
    MultilineString(elems~, ..) => self.visit_multiline_string(elems)
    Constraint(expr~, ty~, ..) =>
      self.visit(expr, expected_type=type_to_string(ty))
    Unit(_) => Unit

    // 处理 ForEach 表达式 (for i in expr)
    ForEach(patterns~, expr~, init~, continue_block~, body~, else_block~, ..) => {
      let iterable_value = self.visit(expr)

      // 检查是否为范围表达式，否则使用默认迭代器
      let range_iterator : RuntimeValue? = match expr {
        Infix(op~, lhs~, rhs~, ..) =>
          match op.name {
            Ident(name="..<") => {
              let start_val = self.visit(lhs)
              let end_val = self.visit(rhs)
              match (start_val, end_val) {
                (Int(start, ..), Int(end, ..)) =>
                  Some(Iter(start.until(end).map(fn(i) { Int(i, raw=None) })))
                _ => None
              }
            }
            Ident(name="..=") => {
              let start_val = self.visit(lhs)
              let end_val = self.visit(rhs)
              match (start_val, end_val) {
                (Int(start, ..), Int(end, ..)) =>
                  Some(
                    Iter(
                      start
                      .until(end, inclusive=true)
                      .map(fn(i) { Int(i, raw=None) }),
                    ),
                  )
                _ => None
              }
            }
            Ident(name=">..") => {
              // 降序区间：a >.. b 迭代 a-1, a-2, ..., b
              let start_val = self.visit(lhs)
              let end_val = self.visit(rhs)
              match (start_val, end_val) {
                (Int(start, ..), Int(end, ..)) =>
                  Some(
                    Iter(
                      (start - 1)
                      .until(end - 1, step=-1)
                      .map(fn(i) { Int(i, raw=None) }),
                    ),
                  )
                _ => None
              }
            }
            _ => None
          }
        _ => None
      }
      let binder_count = patterns.length()
      // 如果不是范围表达式，使用默认迭代器逻辑
      let final_iterator = match range_iterator {
        Some(iter) => iter
        None =>
          match iterable_value {
            Iter(_) => iterable_value // 已经是迭代器，直接使用
            _ =>
              // 如果有多个绑定变量，使用 iter2()，否则使用 iter()
              if binder_count > 1 {
                let iter2 = self.method_call(iterable_value, "iter2", List([]))
                if iter2 is Iter2(_) {
                  iter2
                } else {
                  self.error("iter2 method not found")
                }
              } else {
                let iter = self.method_call(iterable_value, "iter", List([]))
                if iter is Iter(_) {
                  iter
                } else {
                  self.error("iter method not found")
                }
              }
          }
      }

      // 为循环状态变量（累加器）创建外层作用域
      // for i in expr; acc = init { body } nobreak { else }
      self.push_scope(ControlFlow("foreach state"))
      defer self.pop_scope()
      // 绑定循环状态变量
      for init_binder in init {
        let (binder, init_expr) = init_binder
        let init_value = self.visit(init_expr)
        self.current_pkg.env.set(binder.name, init_value)
      }
      let mut loop_broken = false
      let mut break_value = Unit

      // 处理 continue：更新循环状态变量
      fn update_loop_state(
        arr : Array[RuntimeValue],
      ) -> Unit raise ControlFlow {
        if arr.is_empty() {
          // 无显式值：按 continue_block 求值并更新
          for cb in continue_block {
            let (binder, cb_expr) = cb
            let value = self.visit(cb_expr)
            self.current_pkg.env.update(binder.name, value)
          }
        } else {
          // continue v：将值按位置写入循环状态变量
          init.eachi(fn(i, init_binder) {
            if i < arr.length() {
              self.current_pkg.env.update(init_binder.0.name, arr[i])
            }
          })
        }
      }

      // 使用迭代器进行迭代
      match final_iterator {
        Iter(iter_impl) =>
          for value in iter_impl {
            // 创建新作用域来隔离循环变量
            self.push_scope(ControlFlow("foreach"))
            defer self.pop_scope()
            // 绑定循环变量
            match patterns {
              More(@syntax.Pattern::Var(binder), tail=Empty) =>
                // 单个绑定变量：直接绑定值
                self.current_pkg.env.set(binder.name, value)
              _ => ()
            }
            try {
              self.visit(body) |> ignore
              continue
            } catch {
              Break(value) => {
                loop_broken = true
                break_value = value
                break
              }
              Continue(arr) => {
                update_loop_state(arr)
                continue
              }
              e => raise e
            }
          }
        Iter2(iter2_impl) =>
          for first, second in iter2_impl {
            // 创建新作用域来隔离循环变量
            self.push_scope(ControlFlow("foreach"))
            defer self.pop_scope()
            // 绑定循环变量
            match patterns {
              More(
                @syntax.Pattern::Var(binder1),
                tail=More(@syntax.Pattern::Var(binder2), ..),
              ) => {
                self.current_pkg.env.set(binder1.name, first)
                self.current_pkg.env.set(binder2.name, second)
              }
              _ => self.error("foreach: invalid binders")
            }
            try {
              self.visit(body) |> ignore
              continue
            } catch {
              Break(value) => {
                loop_broken = true
                break_value = value
                break
              }
              Continue(arr) => {
                update_loop_state(arr)
                continue
              }
              e => raise e
            }
          }
        _ => self.error("foreach: invalid iterator")
      }
      if loop_broken {
        break_value
      } else {
        match else_block {
          Some(else_expr) => self.visit(else_expr)
          None => Unit
        }
      }
    }
    _ => self.error("visit: unimplemented " + @json.to_json(node).stringify())
  }
}

///|
pub fn ClosureInterpreter::visit_scoped(
  self : ClosureInterpreter,
  node : @syntax.Expr,
  loc : RuntimeLocation,
) -> RuntimeValue raise ControlFlow {
  self.push_scope(loc)
  defer self.pop_scope()
  self.visit(node)
}

///|
/// 检查函数是否为已知函数（存在于任何函数映射中）
pub fn ClosureInterpreter::is_known_function(
  self : ClosureInterpreter,
  name : String,
) -> Bool {
  let actual_name = self.current_pkg.find_stub(name)

  // 检查外部函数
  if self.extern_fns.contains(actual_name) {
    return true
  }

  // 检查嵌入函数
  if self.embedded_fns.contains(actual_name) {
    return true
  }

  // 检查用户定义函数
  if self.current_pkg.find(actual_name).unwrap_or(Unit) is Fn(_) {
    return true
  }
  false
}
