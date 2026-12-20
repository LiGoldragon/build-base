fn main() {
    #[cfg(feature = "link-fixture")]
    println!("{}", closure_fixture::STAMP);
}
