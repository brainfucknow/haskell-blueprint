import CiCdGenerator from 'generator-jhipster/generators/ci-cd';

export default class extends CiCdGenerator {
  constructor(args, opts, features) {
    super(args, opts, { ...features, sbsBlueprint: true });
  }

  get [CiCdGenerator.PREPARING]() {
    return this.asPreparingTaskGroup({
      async preparingTemplateTask() {},
    });
  }
}
