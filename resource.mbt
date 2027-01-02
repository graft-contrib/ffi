///|
/// Acquires a resource with `open()`, runs `body(handle)`, and calls
/// `close(handle)` on both normal return and error unwinding.
pub fn[H, R] with_resource(
  open : () -> H raise?,
  close : (H) -> Unit,
  body : (H) -> R raise?,
) -> R raise? {
  let handle = open()
  defer close(handle)
  body(handle)
}
