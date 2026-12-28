; The outline nvim_outline gives an agent of a SystemVerilog file: design
; units, their parameters and ports, instances, procedural blocks, generate
; blocks, assertions, tasks and functions, typedefs, class members.
;
; Not aerial's query (which <leader>oo uses): that one has no ports or
; parameters, which are most of what an agent needs to know about a module.
; Captures as aerial's: @type is the item, @name its name, kind the word the
; outline prints. sd-nvim-ts.lua names always / initial / final blocks by
; their keyword and label, and a generate block with no label "generate".
;
; Node names are those of gmlarumbe/tree-sitter-systemverilog at the
; revision nvim-treesitter pins (b9b112a). A grammar that renames one makes
; its pattern invalid: each block below (blank-line separated) is compiled
; on its own when the whole file fails, so the rest still outline.

((module_declaration
   [(module_ansi_header name: (_) @name)
    (module_nonansi_header name: (_) @name)]) @type
 (#set! "kind" "module"))

((interface_declaration
   [(interface_ansi_header name: (_) @name)
    (interface_nonansi_header name: (_) @name)]) @type
 (#set! "kind" "interface"))

((program_declaration
   [(program_ansi_header name: (_) @name)
    (program_nonansi_header name: (_) @name)]) @type
 (#set! "kind" "program"))

((package_declaration name: (_) @name) @type
 (#set! "kind" "package"))

((checker_declaration name: (_) @name) @type
 (#set! "kind" "checker"))

((class_declaration name: (_) @name) @type
 (#set! "kind" "class"))

((interface_class_declaration name: (_) @name) @type
 (#set! "kind" "class"))

; parameters: `parameter int W = 8`, a bare `int W = 8` in #( ), localparam,
; and type parameters. One item per name; the line shows the declaration.
((parameter_declaration
   (list_of_param_assignments (param_assignment . (_) @name))) @type
 (#set! "kind" "parameter"))

((parameter_port_declaration
   (list_of_param_assignments (param_assignment . (_) @name))) @type
 (#set! "kind" "parameter"))

((local_parameter_declaration
   (list_of_param_assignments (param_assignment . (_) @name))) @type
 (#set! "kind" "localparam"))

((type_parameter_declaration
   (list_of_type_assignments (type_assignment name: (_) @name))) @type
 (#set! "kind" "parameter"))

; ports: ANSI (in the header) and non-ANSI (`input a, b;` in the body)
((ansi_port_declaration port_name: (_) @name) @type
 (#set! "kind" "port"))

((port_declaration
   (_ [(list_of_port_identifiers [(simple_identifier) (escaped_identifier)] @name)
       (list_of_variable_port_identifiers [(simple_identifier) (escaped_identifier)] @name)])) @type
 (#set! "kind" "port"))

((modport_item . [(simple_identifier) (escaped_identifier)] @name) @type
 (#set! "kind" "modport"))

((type_declaration type_name: (_) @name) @type
 (#set! "kind" "typedef"))

((package_import_declaration (package_import_item) @name) @type
 (#set! "kind" "import"))

((include_compiler_directive (quoted_string) @name) @type
 (#set! "kind" "include"))

((text_macro_definition (text_macro_name) @name) @type
 (#set! "kind" "define"))

; instances: one item per instance name (`ram a (...), b (...);` is two)
((module_instantiation
   (hierarchical_instance (name_of_instance instance_name: (_) @name))) @type
 (#set! "kind" "instance"))

((interface_instantiation
   (hierarchical_instance (name_of_instance instance_name: (_) @name))) @type
 (#set! "kind" "instance"))

((program_instantiation
   (hierarchical_instance (name_of_instance instance_name: (_) @name))) @type
 (#set! "kind" "instance"))

((checker_instantiation (name_of_instance instance_name: (_) @name)) @type
 (#set! "kind" "instance"))

; procedural blocks: kind and name come from the keyword and the label
((always_construct) @type
 (#set! "kind" "always"))

((initial_construct) @type
 (#set! "kind" "initial"))

((final_construct) @type
 (#set! "kind" "final"))

((generate_block name: (_) @name) @type
 (#set! "kind" "generate"))

((generate_block) @type
 (#set! "kind" "generate"))

((concurrent_assertion_item . [(simple_identifier) (escaped_identifier)] @name) @type
 (#set! "kind" "assert"))

((concurrent_assertion_item) @type
 (#set! "kind" "assert"))

((deferred_immediate_assertion_item . [(simple_identifier) (escaped_identifier)] @name) @type
 (#set! "kind" "assert"))

((property_declaration name: (_) @name) @type
 (#set! "kind" "property"))

((sequence_declaration name: (_) @name) @type
 (#set! "kind" "sequence"))

((covergroup_declaration name: (_) @name) @type
 (#set! "kind" "covergroup"))

((clocking_declaration name: (_) @name) @type
 (#set! "kind" "clocking"))

((function_declaration (function_body_declaration name: (_) @name)) @type
 (#set! "kind" "function"))

((task_declaration (task_body_declaration name: (_) @name)) @type
 (#set! "kind" "task"))

; extern, pure virtual and DPI prototypes
((function_prototype name: (_) @name) @type
 (#set! "kind" "function"))

((task_prototype name: (_) @name) @type
 (#set! "kind" "task"))

((class_constructor_declaration "new" @name) @type
 (#set! "kind" "function"))

((constraint_declaration . [(simple_identifier) (escaped_identifier)] @name) @type
 (#set! "kind" "constraint"))

((class_property
   (data_declaration
     (list_of_variable_decl_assignments
       (variable_decl_assignment name: (_) @name)))) @type
 (#set! "kind" "field"))
