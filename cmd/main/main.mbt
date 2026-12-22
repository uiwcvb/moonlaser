///|
fn main {
  let _ = @env.args()
  let _ : String? = Some(@fs.read_file_to_string("moon.mod")) catch {
    _ => None
  }
  println(@lib.version())
}
