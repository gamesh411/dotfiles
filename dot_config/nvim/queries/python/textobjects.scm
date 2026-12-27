; extends

; Arguments (ia/aa): type arguments, loop targets and bare tuples, which the
; plugin's own query leaves out.
(type_parameter
  "," @parameter.outer
  .
  (_) @parameter.inner @parameter.outer)

(type_parameter
  .
  (_) @parameter.inner @parameter.outer
  .
  ","? @parameter.outer)

(pattern_list
  "," @parameter.outer
  .
  (_) @parameter.inner @parameter.outer)

(pattern_list
  .
  (_) @parameter.inner @parameter.outer
  .
  ","? @parameter.outer)

(expression_list
  "," @parameter.outer
  .
  (_) @parameter.inner @parameter.outer)

(expression_list
  .
  (_) @parameter.inner @parameter.outer
  .
  ","? @parameter.outer)

; Accessors (i./a.): one link of a chain such as `.items()`, `.p` or `[x]`.
; @accessor.outer is the expression up to that link, so the link is also found
; with the cursor on what it is applied to.
(call
  function: (attribute
    "." @accessor.link
    attribute: (identifier) @accessor.inner)
  arguments: (argument_list) @accessor.link @accessor.inner) @accessor.outer

((attribute
  "." @accessor.link
  attribute: (identifier) @accessor.link @accessor.inner) @accessor.outer
  (#not-has-parent? @accessor.outer call))

(subscript
  "[" @accessor.link
  "]" @accessor.link) @accessor.outer

(subscript
  "["
  .
  (_) @accessor.inner
  .
  "]")

(subscript
  "["
  .
  (_) @accessor.inner
  (_) @accessor.inner
  .
  "]")

; Type annotations (i:/a:). @annotation.outer is what the annotation belongs to.
(assignment
  ":" @annotation.around
  type: (type) @annotation.around @annotation.inner) @annotation.outer

(typed_parameter
  ":" @annotation.around
  type: (type) @annotation.around @annotation.inner) @annotation.outer

(typed_default_parameter
  ":" @annotation.around
  type: (type) @annotation.around @annotation.inner) @annotation.outer

; From the arrow on, so that this never fires from inside the body.
(function_definition
  "->" @annotation.outer @annotation.around
  return_type: (type) @annotation.around @annotation.inner @annotation.outer)
