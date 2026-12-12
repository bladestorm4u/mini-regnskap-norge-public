import assert from 'node:assert/strict';
import fs from 'node:fs';
import {parse} from '@babel/parser';
import traverse from '@babel/traverse';
import {createTranslator,uiTranslations} from '../src/translations.js';

// A missing dictionary entry used to silently show Vietnamese in the Norwegian UI.
const missing=[];
for(const file of fs.readdirSync('src').filter(name=>/\.(jsx|js)$/.test(name)&&name!=='translations.js')){
  const ast=parse(fs.readFileSync(`src/${file}`,'utf8'),{sourceType:'module',plugins:['jsx']});
  traverse(ast,{CallExpression(path){
    if(path.node.callee.type!=='Identifier'||path.node.callee.name!=='t')return;
    const key=path.node.arguments[0];
    if(key?.type!=='StringLiteral')return;
    for(const language of ['no','en']){
      if(!uiTranslations[key.value]?.[language])missing.push(`${file}:${key.loc.start.line} ${language}: ${key.value}`);
    }
  }});
}
assert.deepEqual(missing,[],`Missing UI translations:\n${missing.join('\n')}`);
assert.equal(createTranslator('no')('Thu nhập'),'Inntekter');
assert.equal(createTranslator('en')('Thu nhập'),'Income');
assert.equal(createTranslator('vi')('Thu nhập'),'Thu nhập');
console.log('Norwegian and English translations cover every literal UI label.');
